#Requires AutoHotkey v2.0
#SingleInstance Off
; editor-keys.ahk -- the shortcut editor (scripts\shortcuts\shortcut-editor.ahk) through a RUNNING C:\ahk-gordon\main.ahk
; (test/vm.sh main): the real window, opened with the real Ctrl+Win+Alt+S, driven with keys and clicks sent
; from this separate process as a keyboard and a mouse send them. Shares no code with lib\: what the window
; shows is read from its log (SNAP_EDITOR_LOG: a "model" line with every row, a "view" line after every
; drawing), the file's bytes with this script's own code, and whether a shortcut works by pressing it at a
; test window and reading that window's frame (docs/shortcut-editor-design.md section 11).
;
;   test/vm.sh main && TIMEOUT=900 test/vm.sh run editor-keys.ahk all
;   test/vm.sh run editor-keys.ahk list,cancel                 some parts; parts:
;
;   list       E1  every shortcut of hotkeys.ahk is listed, in its group, with its label and its chord as a
;              person reads it; nothing read-only, no finding, "No changes"
;   cancel     E27 E15  two changes, then Esc + Discard, the Cancel button + Discard (mouse), the close
;              message + Discard: the file's bytes and time stamp unchanged, no .bak, same process; Esc with
;              the question card keeps editing; with no change Esc closes at once
;   apply      E25 E26  Left half to Ctrl+Win+Alt+Q and the picker to Ctrl+Alt+P (its own modifiers), Apply (a
;              click): exactly those two lines of hotkeys.ahk differ from the backup, the backup is the shipped file,
;              no .tmp / .applied; the script restarted (another process id), the tooltip says so; Ctrl+Win+Alt+Q
;              puts the test window on the left half, Ctrl+Win+Alt+Left does nothing, Ctrl+Alt+P opens the picker,
;              Ctrl+Win+Alt+Space does not, keyboard-keys.ahk's Ctrl+Shift+Alt+F16 still snaps; then Reset all + Apply:
;              the shipped bytes exactly
;   modifier   E24  the shared modifier to Ctrl+Alt+Shift: every plain row shows Ctrl+Alt+Shift+<its key>;
;              Apply (Ctrl+Enter): only the SnapModifier line differs; Ctrl+Alt+Shift+Left snaps, Ctrl+Win+Alt+Left
;              does nothing; Shift alone is refused, a letter is refused
;   conflicts  E23  a duplicate (confirm, both rows "duplicate", Apply off, cleared by a third chord), Win+D
;              (Windows' own: confirm, Esc keeps the old key), Win+E taken after Enter ("warning"), Win+L and
;              Ctrl+Alt+Delete refused, the Office key and Ctrl+Q warned, Ctrl+Shift+Alt+F13 (a key of
;              keyboard-keys.ahk) warned, F13 alone taken as "$F13"; Delete on a row and Reset all put the
;              defaults back
;   leave      E22 E17  a capture ends, the keyboard and the hotkeys given back, on a click outside the card, on
;              another window activated (the snap key then works on it) and after the idle limit; ten openings
;              timed (the editor's own "open" log: key handled to window shown)
;   badfile    E28  hotkeys.ahk broken by hand while the script runs (a syntax error in a settings line): the
;              banner says the file changed; one key changed, Apply: AutoHotkey's check fails, the file is put
;              back (equal to the broken file), the banner quotes AutoHotkey's error with its line, same process,
;              the old keys still work, the change still pending
;   badkeys    keyboard-keys.ahk broken by hand while the script runs (a missing quote): one key of hotkeys.ahk
;              changed, Apply: AutoHotkey's check fails on keyboard-keys.ahk, hotkeys.ahk is put back (the shipped
;              bytes), the banner names keyboard-keys.ahk and quotes AutoHotkey's error with its line, same
;              process, the change still pending; keyboard-keys.ahk is put back afterwards
;   warnkeys   keyboard-keys.ahk given a load-time warning (a name never assigned; a message box by default):
;              Apply: the check fails on it in well under its 5 s, the banner names keyboard-keys.ahk, the line
;              and the name, no checking AutoHotkey process is left behind, hotkeys.ahk is put back
;   startfail  E29  a line in hotkeys.ahk that throws once at start after the Apply: the new instance puts the
;              backup back and starts once more; the third instance shows the "did not load" banner; old keys work
;   readonly   E5   a row written with a variable key: listed read-only with the reason; Enter on it does
;              nothing; another row changed and applied: that one line changes, the read-only line is untouched
;   bom        hotkeys.ahk saved with a byte order mark: every row editable; Apply keeps the mark, one line changes
;   rofile     E32  hotkeys.ahk read-only: Apply says it could not write it, the backup is not read-only; the
;              attribute cleared, Apply again works (a read-only backup would block it)
;   changed    E31  the file loses a row while the window is open, the current row is the last one: Apply (a
;              click) reads it again with the banner, the current row is the same row by id, no error box
;   novalidate E30  SNAP_EDITOR_VALIDATE=0 and a syntax error put in by hand: the new instance does not load,
;              about 3 s later the old one puts the backup back with the banner; AutoHotkey's box closed
;   slowload   E30b the new instance takes longer than 3 s to load (a large #Include): the old one waits for
;              it instead of putting the backup back; the new keys are in the file and work
;   shots      E34  the README's pictures over the real wallpaper -> C:\ahk-gordon\out\shortcuts-*.png
;
; hotkeys.ahk is put back to the shipped bytes (and main.ahk restarted) after every part. One JSON line per
; check; a summary. Exit 1 on any failure.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
CoordMode("Mouse", "Screen")
DetectHiddenWindows(false)

ROOT := "C:\ahk-gordon"
HK := ROOT "\hotkeys.ahk"
KK := ROOT "\keyboard-keys.ahk"
EDLOG := ROOT "\out\editor.jsonl"
FAILS := 0, CHECKS := 0
CWA := ["Ctrl", "LWin", "Alt"]
SHIPPED := ReadBytes(HK)
if !IsObject(SHIPPED) {
    Say('{"error":"no hotkeys.ahk"}')
    ExitApp(1)
}
SHIPPED_TEXT := Decode(SHIPPED)
KK_SHIPPED := ReadBytes(KK)

parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["list", "cancel", "apply", "modifier", "conflicts", "leave", "badfile", "badkeys", "warnkeys", "startfail", "readonly", "bom", "rofile", "changed", "novalidate", "slowload"]

FindMain()
if !MAIN_PID {
    Say('{"error":"main.ahk is not running: test/vm.sh main"}')
    ExitApp(1)
}
TARGET := MakeTarget()
OnExit(AtExit)

for part in parts {
    try {
        switch part {
            case "list":      PartList()
            case "cancel":    PartCancel()
            case "apply":     PartApply()
            case "modifier":  PartModifier()
            case "conflicts": PartConflicts()
            case "leave":     PartLeave()
            case "badfile":   PartBadFile()
            case "badkeys":   PartBadKeys()
            case "warnkeys":  PartWarnKeys()
            case "startfail": PartStartFail()
            case "readonly":  PartReadOnly()
            case "bom":       PartBom()
            case "rofile":    PartRoFile()
            case "changed":   PartChanged()
            case "novalidate": PartNoValidate()
            case "slowload":  PartSlowLoad()
            case "shots":     PartShots()
            default:          Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " " e.Extra " line " e.Line, false)
    try RestoreShipped(part)
    catch as e
        Check("restore after " part ": " e.Message, false)
    Check("after " part ": every modifier key is up", ModsUp(), {down: ModsDown()})
}
Out({summary: "editor-keys", parts: parts.Length, checks: CHECKS, fails: FAILS, pass: FAILS = 0})
ExitApp(FAILS ? 1 : 0)

AtExit(*) {
    try TARGET.Destroy()
    if IsSet(KK_SHIPPED) && IsObject(KK_SHIPPED) && !(Decode(ReadBytes(KK)) == Decode(KK_SHIPPED))
        try WriteBytes(KK, KK_SHIPPED)
    if !(Decode(ReadBytes(HK)) == SHIPPED_TEXT)
        try WriteBytes(HK, SHIPPED)
}

; ================================================================ helpers: checks, files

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

; every byte, a byte order mark included (FileOpen would step over one)
ReadBytes(path) {
    try
        return FileRead(path, "RAW")
    return ""
}

WriteBytes(path, b) {
    f := FileOpen(path, "w")
    f.RawWrite(b, b.Size)
    f.Close()
}

WriteText(path, text) {
    n := StrPut(text, "UTF-8"), b := Buffer(n, 0)
    StrPut(text, b, "UTF-8"), b.Size := n - 1
    WriteBytes(path, b)
}

Decode(b) {
    if !IsObject(b)
        return ""
    z := Buffer(b.Size + 4, 0)
    if b.Size
        DllCall("RtlMoveMemory", "ptr", z, "ptr", b, "uptr", b.Size)
    return StrGet(z, "UTF-8")
}

FileText(path) => Decode(ReadBytes(path))

; the lines that differ between two texts: [{n, a, b}] (texts with the same line count only; else one entry n=0)
LineDiff(ta, tb) {
    la := StrSplit(ta, "`n"), lb := StrSplit(tb, "`n")
    out := []
    if la.Length != lb.Length
        return [{n: 0, a: la.Length " lines", b: lb.Length " lines"}]
    for i, x in la
        if !(x == lb[i])
            out.Push({n: i, a: x, b: lb[i]})
    return out
}

; the shipped text with one line replaced, written out by this test (never by the editor's writer)
Replaced(text, old, new) {
    if !InStr(text, old, true)
        throw Error("fixture: not found: " old)
    return StrReplace(text, old, new, true, , 1)
}

ModsDown() {
    s := ""
    for k in ["LControl", "RControl", "LWin", "RWin", "LAlt", "RAlt", "LShift", "RShift"]
        if DllCall("GetAsyncKeyState", "int", GetKeyVK(k), "short") & 0x8000
            s .= k " "
    return Trim(s)
}

ModsUp() => ModsDown() = ""

; ================================================================ helpers: main.ahk and its log

FindMain() {
    global MAIN_PID
    DetectHiddenWindows(true)
    h := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey")
    MAIN_PID := h ? WinGetPID(h) : 0
    DetectHiddenWindows(false)
    return MAIN_PID
}

LogLines() {
    txt := ""
    loop 5 {
        try {
            f := FileOpen(EDLOG, "r", "UTF-8")               ; no sharing flags = shared for read, write, delete (FileRead is not)
            txt := f.Read(), f.Close()
            break
        }
        Sleep(5)
    }
    out := []
    for L in StrSplit(txt, "`n", "`r")
        if SubStr(L, -1) = "}"
            out.Push(L)
    return out
}

MarkLog() => LogLines().Length

; a field of a JSON log line: a string (unescaped) or a number
F(line, key) {
    if RegExMatch(line, '"' key '":"((?:[^"\\]|\\.)*)"', &m)
        return StrReplace(StrReplace(StrReplace(m[1], '\"', '"'), "\n", "`n"), "\\", "\")
    if RegExMatch(line, '"' key '":(-?[\d.]+)', &m)
        return m[1]
    return ""
}

; the newest log line of an event after mark (0 = any), or ""
LastEv(ev, mark := 0) {
    lines := LogLines()
    k := lines.Length
    while k > mark {
        if InStr(lines[k], '"ev":"' ev '"')
            return lines[k]
        k--
    }
    return ""
}

; wait until the newest "view" line after mark satisfies fn(line); returns it or "" after timeout
WaitView(fn, mark := 0, timeout := 3000) {
    t0 := A_TickCount
    loop {
        v := LastEv("view", mark)
        if v != "" && fn(v)
            return v
        if A_TickCount - t0 > timeout
            return ""
        Sleep(30)
    }
}

View() => LastEv("view")

; the rows of the newest "model" line: [{id, label, text, key, file, state, editable, group, why, findings}]
Rows() {
    L := LastEv("model")
    out := []
    S := '"((?:[^"\\]|\\.)*)"'
    pat := '\{"id":' S ',"label":' S ',"text":' S ',"key":' S ',"file":' S ',"state":"([\w -]*)","editable":(\d),"group":' S ',"why":' S ',"findings":\[(.*?)\]\}'
    pos := 1
    while pos := RegExMatch(L, pat, &m, pos) {
        U(s) => StrReplace(StrReplace(s, '\"', '"'), "\\", "\")
        fs := "", p2 := 1
        while p2 := RegExMatch(m[10], '"id":"(F\d)"', &x, p2)
            fs .= (fs = "" ? "" : " ") x[1], p2 += x.Len
        out.Push({id: U(m[1]), label: U(m[2]), text: U(m[3]), key: U(m[4]), file: U(m[5]), state: m[6], editable: Integer(m[7])
            , group: U(m[8]), why: U(m[9]), findings: fs, raw: m[10]})
        pos += m.Len
    }
    return out
}

RowById(id) {
    for r in Rows()
        if r.id = id
            return r
    return ""
}

RowIndex(id) {
    for i, r in Rows()
        if r.id = id
            return i
    return 0
}

Editor() {
    h := WinExist("Edit shortcuts ahk_class AutoHotkeyGUI ahk_pid " MAIN_PID)
    return h && DllCall("IsWindowVisible", "ptr", h) ? h : 0
}

; (Re)start main.ahk with the test logs, as test/vm.sh main does, and wait for its "start" line
StartMain() {
    global MAIN_PID
    for k, v in Map("SNAP_PICKER_LOG", ROOT "\out\picker.jsonl", "SNAP_SPLIT_LOG", ROOT "\out\split.jsonl"
        , "SNAP_SAVE_LOG", ROOT "\out\save.jsonl", "SNAP_SAVE_FILE", ROOT "\run\saved-arrangements.ini", "SNAP_EDITOR_LOG", EDLOG)
        EnvSet(k, v)
    mark := MarkLog()
    old := MAIN_PID
    if old
        try ProcessClose(old)
    ProcessWaitClose(old, 3)
    Run('"' A_AhkPath '" "' ROOT '\main.ahk"')
    t0 := A_TickCount
    while A_TickCount - t0 < 8000 {
        Sleep(100)
        if FindMain() && MAIN_PID != old && LastEv("start", mark) != ""
            break
    }
    Sleep(400)
    return MAIN_PID != old
}

RestoreShipped(part) {
    changed := !(FileText(HK) == SHIPPED_TEXT)
    for ext in [".bak", ".tmp", ".applied"]
        try FileDelete(HK ext)
    if changed
        WriteBytes(HK, SHIPPED)
    ; the script must run the shipped file: restarted when the file was changed or the editor is open
    if changed || Editor() || !FindMain() || part = "startfail" || part = "readonly" || part = "badfile" || part = "badkeys" || part = "warnkeys" || part = "novalidate" || part = "slowload"
        StartMain()
    Check("after " part ": hotkeys.ahk is the shipped file", FileText(HK) == SHIPPED_TEXT)
}

; ================================================================ helpers: keys and mouse

Down(k) => (SendLevel(1), SendEvent("{" k " down}"), SendLevel(0))
Up(k) => (SendLevel(1), SendEvent("{" k " up}"), SendLevel(0))

Tap(k, n := 1) {
    loop n
        Down(k), Sleep(30), Up(k), Sleep(50)
}

; a chord as a keyboard sends it: the modifiers one after the other, the key, then the modifiers released
; in reverse order
Chord(mods, key) {
    for m in mods
        Down(m), Sleep(60)
    Sleep(30)
    if key != ""
        Down(key), Sleep(60), Up(key)
    Sleep(60)
    loop mods.Length
        Up(mods[mods.Length + 1 - A_Index]), Sleep(45)
    Sleep(80)
}


OpenEditor() {
    mark := MarkLog()
    if (h := Editor()) {
        WinActivate(h)
        return h
    }
    Chord(CWA, "s")
    t0 := A_TickCount
    while A_TickCount - t0 < 3000 {
        if (h := Editor()) && DllCall("GetForegroundWindow", "ptr") = h && LastEv("view", mark) != ""
            return h
        Sleep(30)
    }
    Check("the editor opened and has the focus", false, {fg: SafeGet(() => WinGetTitle("A"))})
    return 0
}

; the client rectangle of the editor in screen pixels, and its scale against 96 DPI
Client() {
    h := Editor()
    c := ClientOf(h)
    c.k := c.w / 560
    return c
}

ClickAt(x, y) {
    MouseMove(x, y, 0), Sleep(80)
    MouseClick("Left", x, y, 1, 0), Sleep(150)
}

; the buttons under the list, from the design's sizes (section 3.6): Apply and Cancel at least 76 DIP wide
ClickButton(name) {
    c := Client(), k := c.k
    y := c.b - Round(16 * k) - Round(15 * k)
    switch name {
        case "apply":  x := c.r - Round(16 * k) - Round(38 * k)
        case "cancel": x := c.r - Round(16 * k) - Round(76 * k) - Round(8 * k) - Round(38 * k)
        case "reset":  x := c.l + Round(16 * k) + Round(30 * k)
    }
    ClickAt(x, y)
}

; a button of the card (as wide as the list, 230 DIP high, centred on it); right = the rightmost button
ClickCardButton(which) {
    c := Client(), k := c.k
    cl := c.l + Round(16 * k)
    ct := c.t + Round(46 * k) + (Round(394 * k) - Round(230 * k)) // 2
    y := ct + Round(200 * k)
    x := which = "right" ? cl + Round(528 * k) - Round(16 * k) - Round(30 * k) : cl + Round(16 * k) + Round(30 * k)
    ClickAt(x, y)
}

; put the keyboard on a row (Home, then Down) and start its capture; returns when the card is listening
StartCapture(id) {
    n := RowIndex(id)
    if !n
        throw Error("no row " id)
    Tap("Home"), Tap("Down", n - 1)
    v := WaitView((v) => F(v, "cur") = "row:" n, 0, 2000)
    if !Check("the keyboard is on row " id, v != "")
        return false
    mark := MarkLog()
    Tap("Enter")
    v := WaitView((v) => F(v, "state") = "listen", mark, 3000)
    return Check("capture of " id " is listening", v != "", {state: F(View(), "state")})
}

; a capture of row id: press the chord, return the newest view
CaptureChord(id, mods, key) {
    if !StartCapture(id)
        return ""
    mark := MarkLog()
    Chord(mods, key)
    Sleep(250)
    return LastEv("view", mark)
}

; ================================================================ helpers: the test window

MakeTarget() {
    g := Gui("+Resize", "editor-keys target")
    g.BackColor := "2E7D32"
    g.Show("w520 h380 Hide")
    return g
}

PlaceTarget() {
    wa := WorkAreaOf().wa
    DllCall("ShowWindow", "ptr", TARGET.Hwnd, "int", 1)
    EnsureRestored(TARGET.Hwnd)
    MoveFrame(TARGET.Hwnd, wa.l + wa.w // 4, wa.t + wa.h // 5, 520, 380)
    loop 3 {
        try WinActivate(TARGET.Hwnd)
        if WinWaitActive(TARGET.Hwnd, , 1)
            break
    }
    Sleep(150)
    return FrameOf(TARGET.Hwnd)
}

HideTarget() => DllCall("ShowWindow", "ptr", TARGET.Hwnd, "int", 0)

; press a chord at the test window: "left" (frame on the left half of the work area), "none" (not moved)
; or "moved"
PressAtTarget(mods, key) {
    f0 := PlaceTarget()
    Chord(mods, key)
    Sleep(500)
    f1 := FrameOf(TARGET.Hwnd)
    wa := WorkAreaOf(TARGET.Hwnd).wa
    if RectEq(f0, f1)
        return "none"
    if Abs(f1.l - wa.l) <= 1 && Abs(f1.t - wa.t) <= 1 && Abs(f1.w - wa.w // 2) <= 1 && Abs(f1.b - wa.b) <= 1
        return "left"
    return "moved " RectStr(f1)
}

; ================================================================ helpers: Apply and the restart

; after Apply: wait for another main.ahk process and its "start" line; returns ms from t0, or -1
WaitRestart(oldPid, mark, t0, timeout := 6000) {
    while QPC() - t0 < timeout {
        if FindMain() && MAIN_PID != oldPid && (s := LastEv("start", mark)) != ""
            return Round(QPC() - t0)
        Sleep(20)
    }
    FindMain()
    return -1
}

TipText(pid) {
    for h in WinGetList("ahk_class tooltips_class32 ahk_pid " pid)
        if DllCall("IsWindowVisible", "ptr", h) {
            t := ""
            try t := TooltipText(h)
            return t = "" ? "<shown>" : t
        }
    return ""
}

; (written again from save-keys.ahk) The text of another process's tooltip window: TTM_ENUMTOOLSW for its first tool, then TTM_GETTEXTW, with
; the TOOLINFOW and the text buffer in that process's memory (a tooltip has no window text of its own).
TooltipText(hTip) {
    pid := WinGetPID("ahk_id " hTip)
    hp := DllCall("OpenProcess", "uint", 0x0038, "int", 0, "uint", pid, "ptr")       ; VM_OPERATION | VM_READ | VM_WRITE
    if !hp
        return ""
    tiSize := A_PtrSize = 8 ? 72 : 48, textOff := A_PtrSize = 8 ? 48 : 36, chars := 1024
    rem := DllCall("VirtualAllocEx", "ptr", hp, "ptr", 0, "uptr", tiSize + chars * 2, "uint", 0x3000, "uint", 4, "ptr")
    s := ""
    if rem {
        ti := Buffer(tiSize, 0), NumPut("uint", tiSize, ti)
        DllCall("WriteProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
        if DllCall("SendMessageTimeoutW", "ptr", hTip, "uint", 0x43A, "ptr", 0, "ptr", rem, "uint", 2, "uint", 200, "ptr*", &got := 0, "ptr") && got {   ; TTM_ENUMTOOLSW
            DllCall("ReadProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
            NumPut("ptr", rem + tiSize, ti, textOff)
            DllCall("WriteProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
            DllCall("SendMessageTimeoutW", "ptr", hTip, "uint", 0x438, "ptr", chars, "ptr", rem, "uint", 2, "uint", 200, "ptr*", &got, "ptr")   ; TTM_GETTEXTW
            buf := Buffer(chars * 2, 0)
            DllCall("ReadProcessMemory", "ptr", hp, "ptr", rem + tiSize, "ptr", buf, "uptr", chars * 2, "ptr", 0)
            s := StrGet(buf, "UTF-16")
        }
        DllCall("VirtualFreeEx", "ptr", hp, "ptr", rem, "uptr", 0, "uint", 0x8000)
    }
    DllCall("CloseHandle", "ptr", hp)
    return s
}


; ================================================================ parts

PartList() {
    static EXPECT := "
    (
Shared modifier~Modifier, held with every key~Ctrl+Win+Alt
Snapping~Left half~Ctrl+Win+Alt+Left
Snapping~Right half~Ctrl+Win+Alt+Right
Snapping~Top half~Ctrl+Win+Alt+Up
Snapping~Bottom half~Ctrl+Win+Alt+Down
Snapping~Top-left quarter~Ctrl+Win+Alt+U
Snapping~Top-right quarter~Ctrl+Win+Alt+I
Snapping~Bottom-left quarter~Ctrl+Win+Alt+J
Snapping~Bottom-right quarter~Ctrl+Win+Alt+K
Snapping~Left third~Ctrl+Win+Alt+D
Snapping~Centre third~Ctrl+Win+Alt+F
Snapping~Right third~Ctrl+Win+Alt+G
Snapping~Left two-thirds~Ctrl+Win+Alt+E
Snapping~Right two-thirds~Ctrl+Win+Alt+T
Snapping~Left fourth (25%)~Ctrl+Win+Alt+C
Snapping~Centre half (50%)~Ctrl+Win+Alt+V
Snapping~Right fourth (25%)~Ctrl+Win+Alt+B
Snapping~Top third~Ctrl+Win+Alt+Y
Snapping~Middle third~Ctrl+Win+Alt+H
Snapping~Bottom third~Ctrl+Win+Alt+N
Snapping~Top two-thirds~Ctrl+Win+Alt+O
Snapping~Bottom two-thirds~Ctrl+Win+Alt+L
Snapping~Top-left sixth~Ctrl+Win+Alt+7
Snapping~Top-centre sixth~Ctrl+Win+Alt+8
Snapping~Top-right sixth~Ctrl+Win+Alt+9
Snapping~Bottom-left sixth~Ctrl+Win+Alt+M
Snapping~Bottom-centre sixth~Ctrl+Win+Alt+,
Snapping~Bottom-right sixth~Ctrl+Win+Alt+.
Snapping~Whole work area~Ctrl+Win+Alt+Enter
Layouts~Top and bottom~Ctrl+Win+Alt+1
Layouts~Left and right~Ctrl+Win+Alt+2
Layouts~Three columns~Ctrl+Win+Alt+3
Layouts~Four-way (2 x 2)~Ctrl+Win+Alt+4
Layouts~25% | 50% | 25%~Ctrl+Win+Alt+5
Layouts~Six-way (3 x 2)~Ctrl+Win+Alt+6
Layout picker~Open the layout picker~Ctrl+Win+Alt+Space
Saved arrangements~Bring back arrangement 1~Ctrl+Win+Alt+F1
Saved arrangements~Bring back arrangement 2~Ctrl+Win+Alt+F2
Saved arrangements~Bring back arrangement 3~Ctrl+Win+Alt+F3
Saved arrangements~Save arrangement 1~Ctrl+Win+Alt+F5
Saved arrangements~Save arrangement 2~Ctrl+Win+Alt+F6
Saved arrangements~Save arrangement 3~Ctrl+Win+Alt+F7
Clipboard history~Open clipboard history~Win+V
Shortcut editor~Open this window~Ctrl+Win+Alt+S
    )"
    PlaceTarget()
    t0 := QPC()
    h := OpenEditor()
    ms := Round(QPC() - t0)
    if !Check("list: Ctrl+Win+Alt+S opens the window and gives it the focus", h, {ms: ms})
        return
    c := Client()
    wa := WorkAreaOf(h).wa, r := RectOf(h)
    dpi := DllCall("GetDpiForWindow", "ptr", h, "uint")
    want := Map(96, "560x559", 120, "700x699", 144, "840x840")
    Check("list: the client size of the design at this scale, the window inside the work area", want.Has(dpi) && c.w "x" c.h = want[dpi]
        && r.l >= wa.l && r.t >= wa.t && r.r <= wa.r && r.b <= wa.b, {dpi: dpi, client: c.w "x" c.h, window: RectStr(r)})
    rws := Rows()
    exp := StrSplit(EXPECT, "`n", "`r")
    Check("list: 44 rows", rws.Length = 44 && exp.Length = 44, {rows: rws.Length})
    bad := ""
    for i, line in exp {
        e := StrSplit(line, "~")
        if i > rws.Length {
            bad .= "missing " e[2] "; "
            continue
        }
        r := rws[i]
        if !(r.group == e[1] && r.label == e[2] && r.text == e[3] && r.editable = 1 && r.state = "" && r.findings = "")
            bad .= i ": " r.group "/" r.label "/" r.text "/" r.editable "/" r.state "/" r.findings " (want " e[1] "/" e[2] "/" e[3] "); "
    }
    Check("list: every row in its group and order, with its label and chord, editable, no finding", bad = "", {bad: bad})
    v := View()
    Check("list: no banner, 'No changes', Apply off, the first row current", F(v, "banner") = "" && F(v, "summary") = "No changes"
        && F(v, "apply") = "0" && F(v, "cur") = "row:1", {view: v})
    ; the key again: still one window, it keeps the focus
    Chord(CWA, "s"), Sleep(300)
    n := WinGetList("Edit shortcuts ahk_class AutoHotkeyGUI ahk_pid " MAIN_PID).Length
    Check("list: the key again leaves one window, in front", n = 1 && DllCall("GetForegroundWindow", "ptr") = Editor(), {windows: n})
    ; the tray menu: first item "Edit shortcuts...", the default
    mark := MarkLog()
    Tap("Escape")
    Sleep(300)
    Check("list: Esc with nothing changed closes at once", !Editor() && InStr(LastEv("close", mark), '"pending":0'))
}

PartCancel() {
    before := FileText(HK), t0 := FileGetTime(HK, "M"), pid := MAIN_PID
    PlaceTarget()
    OpenEditor()
    ; two changes
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    CaptureChord("SnapKeys/SnapRightHalf", CWA, "w")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    Check("cancel: two rows changed", RowById("SnapKeys/SnapLeftHalf").text = "Ctrl+Win+Alt+Q" && RowById("SnapKeys/SnapRightHalf").text = "Ctrl+Win+Alt+W"
        && F(View(), "summary") = "2 changed", {summary: F(View(), "summary")})
    ; Esc: the question card; Esc keeps editing
    mark := MarkLog()
    Tap("Escape")
    Check("cancel: Esc with changes asks first", WaitView((v) => F(v, "state") = "question", mark) != "")
    mark := MarkLog()
    Tap("Escape")
    Check("cancel: Esc on the question keeps editing", WaitView((v) => F(v, "state") = "list", mark) != "" && Editor())
    ; Esc, then Tab to Discard, Enter
    Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(100)
    mark := MarkLog()
    Tap("Enter"), Sleep(300)
    Check("cancel: Esc + Discard closes", !Editor() && InStr(LastEv("close", mark), '"why":"discard"'))
    ; the Cancel button and the card's Discard, by mouse
    OpenEditor()
    CaptureChord("SnapKeys/SnapTopHalf", CWA, "w")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog()
    ClickButton("cancel")
    Check("cancel: the Cancel button asks first", WaitView((v) => F(v, "state") = "question", mark) != "")
    ClickCardButton("right")
    Sleep(300)
    Check("cancel: a click on Discard closes", !Editor())
    ; the close button (WM_CLOSE) + Discard
    OpenEditor()
    CaptureChord("SnapKeys/SnapTopHalf", CWA, "w")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog()
    PostMessage(0x0112, 0xF060, 0, , "ahk_id " Editor())                ; SC_CLOSE, what the title bar's X sends
    Check("cancel: the close button asks first", WaitView((v) => F(v, "state") = "question", mark) != "")
    Tap("Tab"), Sleep(100), Tap("Enter"), Sleep(300)
    Check("cancel: closed after Discard", !Editor())
    Check("cancel: hotkeys.ahk byte-identical, same time stamp, no backup, same process", FileText(HK) == before
        && FileGetTime(HK, "M") = t0 && !FileExist(HK ".bak") && FindMain() = pid)
}

PartApply() {
    before := FileText(HK), pid := MAIN_PID
    PlaceTarget()
    OpenEditor()
    v := CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    r := RowById("SnapKeys/SnapLeftHalf")
    Check("apply: Left half pending as Ctrl+Win+Alt+Q, 'changed'", r.text = "Ctrl+Win+Alt+Q" && r.key = "q" && r.state = "changed"
        && F(View(), "apply") = "1", {row: r.text, state: r.state, key: r.key})
    ; the picker to Ctrl+Alt+P: a key with its own modifiers (a warning: Ctrl and Alt are programs' own)
    CaptureChord("picker", ["Ctrl", "Alt"], "p")             ; Ctrl and Alt together: no warning, taken at once
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    r := RowById("picker")
    Check("apply: the picker pending as Ctrl+Alt+P, written ^!p", r.text = "Ctrl+Alt+P" && r.key = "^!p", {row: r.text, key: r.key})
    mark := MarkLog(), t0 := QPC()
    ClickButton("apply")
    ms := WaitRestart(pid, mark, t0)
    Check("apply: the script restarted (another process)", ms >= 0, {ms: ms, pid: MAIN_PID})
    Sleep(200)
    tip := TipText(MAIN_PID)
    Check("apply: the tooltip says so", tip = "Shortcuts saved: 2 changed. The script was restarted.", {tip: tip})
    after := FileText(HK)
    want := Replaced(before, '    ["Left",    SnapLeftHalf],', '    ["q",       SnapLeftHalf],')
    want := Replaced(want, 'SnapPickerKey := "Space"', 'SnapPickerKey := "^!p"  ')
    d := LineDiff(FileText(HK ".bak"), after)
    Check("apply: hotkeys.ahk is the expected text", after == want, {diff: J(LineDiff(want, after))})
    Check("apply: exactly the two changed lines differ from the backup", d.Length = 2, {diff: J(d)})
    Check("apply: the backup is the file as it was", FileText(HK ".bak") == before)
    Check("apply: no .tmp and no .applied left", !FileExist(HK ".tmp") && !FileExist(HK ".applied"))
    ap := LastEv("apply", 0)
    Check("apply: the log has the steps", InStr(ap, "read=") && InStr(ap, "write=") && InStr(ap, "validate=") && InStr(ap, "mark="), {apply: ap})
    res := PressAtTarget(CWA, "q")
    Check("apply: Ctrl+Win+Alt+Q now puts a window on the left half", res = "left", {result: res, msFromApplyToStart: ms})
    res := PressAtTarget(CWA, "Left")
    Check("apply: Ctrl+Win+Alt+Left no longer moves it", res = "none", {result: res})
    res := PressAtTarget(["Ctrl", "Shift", "Alt"], "F16")
    Check("apply: keyboard-keys.ahk still loaded after the restart: Ctrl+Shift+Alt+F16 puts a window on the left half", res = "left", {result: res})
    ; Ctrl+Alt+P opens the picker (its log), Ctrl+Win+Alt+Space no longer does
    PlaceTarget()
    pl := ROOT "\out\picker.jsonl"
    Since(n) {
        t := ""
        try t := FileRead(pl, "UTF-8")
        return SubStr(t, n + 1)
    }
    Size() {
        try return StrLen(FileRead(pl, "UTF-8"))
        return 0
    }
    n0 := Size()
    Chord(["Ctrl", "Alt"], "p"), Sleep(400)
    got := Since(n0)
    Check("apply: Ctrl+Alt+P opens the picker", InStr(got, '"ev":"open"'), {log: SubStr(got, 1, 200)})
    Tap("Escape"), Sleep(300)
    n0 := Size()
    Chord(CWA, "Space"), Sleep(400)
    got := Since(n0)
    Check("apply: Ctrl+Win+Alt+Space no longer opens it", !InStr(got, '"ev":"open"'), {log: SubStr(got, 1, 200)})
    ; E26: Reset all, Apply: the shipped bytes again
    pid := MAIN_PID
    OpenEditor()
    ClickButton("reset")
    v := WaitView((v) => F(v, "summary") = "2 changed", 0, 2000)
    Check("apply: Reset all makes both rows pending back", v != "" && RowById("SnapKeys/SnapLeftHalf").text = "Ctrl+Win+Alt+Left"
        && RowById("picker").text = "Ctrl+Win+Alt+Space")
    mark := MarkLog(), t0 := QPC()
    Down("Ctrl"), Sleep(40), Tap("Enter"), Up("Ctrl")
    ms := WaitRestart(pid, mark, t0)
    Check("apply: Ctrl+Enter applies and restarts", ms >= 0, {ms: ms})
    Check("apply: Reset all + Apply gives the shipped bytes exactly", FileText(HK) == SHIPPED_TEXT, {diff: J(LineDiff(SHIPPED_TEXT, FileText(HK)))})
    Check("apply: the backup is the file of the first Apply", FileText(HK ".bak") == after)
    res := PressAtTarget(CWA, "Left")
    Check("apply: Ctrl+Win+Alt+Left works again", res = "left", {result: res})
}

PartModifier() {
    before := FileText(HK), pid := MAIN_PID
    PlaceTarget()
    OpenEditor()
    ; Shift alone: refused, still listening; a letter: refused
    if StartCapture("modifier") {
        mark := MarkLog()
        Chord(["Shift"], "")
        v := WaitView((v) => F(v, "msg") != "", mark, 1500)
        Check("modifier: Shift alone is refused, the capture goes on", F(v, "msg") = "Needs Ctrl, Win or Alt" && F(v, "state") = "listen", {view: v})
        mark := MarkLog()
        Chord([], "a")
        v := WaitView((v) => F(v, "msg") = "Only Ctrl, Win, Alt and Shift here", mark, 1500)
        Check("modifier: a letter is refused", v != "" && F(v, "state") = "listen", {view: LastEv("view", mark)})
        ; Ctrl+Alt+Shift held, then let go
        mark := MarkLog()
        Chord(["Ctrl", "Alt", "Shift"], "")
        WaitView((v) => F(v, "state") = "list", mark, 2000)
    }
    rws := Rows(), bad := ""
    for r in rws {
        if r.id = "modifier"
            ok := r.text = "Ctrl+Alt+Shift" && r.key = "^!+" && r.state = "changed"
        else if r.id = "clipboard"
            ok := r.text = "Win+V" && r.state = ""
        else
            ok := InStr(r.text, "Ctrl+Alt+Shift+") = 1 && r.state = ""
        if !ok
            bad .= r.id ": " r.text " " r.state "; "
    }
    Check("modifier: every shared row moves to Ctrl+Alt+Shift, no finding", bad = "" && rws.Length = 44, {bad: bad})
    Check("modifier: summary '1 changed'", F(View(), "summary") = "1 changed", {summary: F(View(), "summary")})
    mark := MarkLog(), t0 := QPC()
    Down("Ctrl"), Sleep(40), Tap("Enter"), Up("Ctrl")
    ms := WaitRestart(pid, mark, t0)
    Check("modifier: applied and restarted", ms >= 0, {ms: ms})
    after := FileText(HK)
    want := Replaced(before, 'SnapModifier := "^#!"', 'SnapModifier := "^!+"')
    Check("modifier: only the SnapModifier line changed, as expected", after == want, {diff: J(LineDiff(before, after))})
    res := PressAtTarget(["Ctrl", "Alt", "Shift"], "Left")
    Check("modifier: Ctrl+Alt+Shift+Left snaps", res = "left", {result: res})
    res := PressAtTarget(CWA, "Left")
    Check("modifier: Ctrl+Win+Alt+Left does nothing now", res = "none", {result: res})
    ; the editor follows: Ctrl+Alt+Shift+S opens it
    Chord(["Ctrl", "Alt", "Shift"], "s"), Sleep(500)
    Check("modifier: Ctrl+Alt+Shift+S opens the editor", Editor() != 0)
    if Editor()
        Tap("Escape"), Sleep(200)
}

PartConflicts() {
    before := FileText(HK)
    PlaceTarget()
    OpenEditor()
    ; F1: Left half <- Ctrl+Win+Alt+Right (Right half's): confirm, Enter
    v := CaptureChord("SnapKeys/SnapLeftHalf", CWA, "Right")
    Check("conflicts: a duplicate asks first", F(v, "state") = "confirm" && InStr(F(v, "msg"), "Right half uses Ctrl+Win+Alt+Right. Both rows will be marked") = 1
        && F(v, "msgKind") = "danger", {view: v})
    mark := MarkLog()
    Tap("Enter")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    a := RowById("SnapKeys/SnapLeftHalf"), b := RowById("SnapKeys/SnapRightHalf"), v := View()
    Check("conflicts: both rows 'duplicate', Apply off, the summary says so", a.state = "duplicate" && b.state = "duplicate" && InStr(a.findings, "F1")
        && F(v, "apply") = "0" && F(v, "summary") = "1 duplicate: give one of them another key", {a: a.state, b: b.state, summary: F(v, "summary")})
    CaptureChord("SnapKeys/SnapRightHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    a := RowById("SnapKeys/SnapLeftHalf"), b := RowById("SnapKeys/SnapRightHalf")
    Check("conflicts: a third chord clears both, Apply on", a.state = "changed" && b.state = "changed" && F(View(), "apply") = "1", {a: a.state, b: b.state})
    ; F5: Win+D on Left third: confirm with Windows' text; Esc keeps the old key
    nExplorer := WinGetList("ahk_class CabinetWClass").Length
    v := CaptureChord("SnapKeys/SnapLeftThird", ["LWin"], "d")
    Check("conflicts: Win+D reached only the editor (still in front, still shown)", DllCall("GetForegroundWindow", "ptr") = Editor() && !DllCall("IsIconic", "ptr", Editor()))
    Check("conflicts: Win+D asks first with what Windows does", F(v, "state") = "confirm"
        && F(v, "msg") = "Windows uses Win+D: show or hide the desktop. This shortcut would take its place." && F(v, "msgKind") = "warn", {view: v})
    mark := MarkLog()
    Down("Ctrl"), Sleep(120), Up("Ctrl"), Sleep(250)
    v := View()
    Check("conflicts: Ctrl pressed and let go while asking leaves the card on Win+D", F(v, "state") = "confirm" && F(v, "big") = "Win+D", {big: F(v, "big"), state: F(v, "state")})
    mark := MarkLog()
    Tap("Escape")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    Check("conflicts: Esc keeps the old key", RowById("SnapKeys/SnapLeftThird").text = "Ctrl+Win+Alt+D")
    ; Win+E, Enter: taken, 'warning'
    CaptureChord("SnapKeys/SnapLeftThird", ["LWin"], "e")
    mark := MarkLog()
    Tap("Enter")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    r := RowById("SnapKeys/SnapLeftThird")
    Check("conflicts: Win+E opened no Explorer window, the editor still in front", WinGetList("ahk_class CabinetWClass").Length = nExplorer
        && DllCall("GetForegroundWindow", "ptr") = Editor())
    Check("conflicts: Win+E taken after Enter, 'warning', written as its own chord", r.text = "Win+E" && r.key = "#e" && r.state = "warning", {row: r.text, key: r.key, state: r.state})
    ; F2: Win+L refused; F3: Ctrl+Alt+Delete refused; the capture goes on; Esc ends it
    v := CaptureChord("SnapKeys/SnapTopHalf", ["LWin"], "l")
    Check("conflicts: Win+L is refused", F(v, "state") = "listen" && F(v, "msg") = "Win+L always locks the PC. Windows does not let a program take it."
        && F(v, "msgKind") = "danger", {view: v})
    mark := MarkLog()
    Chord(["Ctrl", "Alt"], "Delete"), Sleep(250)
    v := LastEv("view", mark)
    Check("conflicts: Ctrl+Alt+Delete is refused", F(v, "state") = "listen" && F(v, "msg") = "Ctrl+Alt+Delete always opens Windows' security screen.", {view: v})
    mark := MarkLog()
    Tap("Escape")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    Check("conflicts: nothing taken", RowById("SnapKeys/SnapTopHalf").text = "Ctrl+Win+Alt+Up")
    ; F6: the Office key; F8: Ctrl+Q
    v := CaptureChord("SnapKeys/SnapTopHalf", ["Ctrl", "LWin", "Alt", "Shift"], "q")
    Check("conflicts: Ctrl+Win+Alt+Shift+Q warns about the Office key", F(v, "state") = "confirm" && InStr(F(v, "msg"), "Ctrl+Win+Alt+Shift is the Office key"), {view: v})
    mark := MarkLog()
    Chord(["Ctrl"], "q"), Sleep(250)
    v := LastEv("view", mark)
    Check("conflicts: another chord while asking is judged again: Ctrl+Q warns", F(v, "state") = "confirm"
        && F(v, "msg") = "Programs use Ctrl and Alt shortcuts themselves. Ctrl+Q would no longer reach them.", {view: v})
    mark := MarkLog()
    Tap("Escape")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    ; F9: a chord keyboard-keys.ahk binds (Top Left Quarter): asked first, the keyboard key not fired; Esc keeps the old key
    f0 := FrameOf(Editor())                     ; the active window: the keyboard key, had it fired, would snap it
    v := CaptureChord("SnapKeys/SnapTopHalf", ["Ctrl", "Shift", "Alt"], "F13")
    Check("conflicts: a keyboard-keys.ahk chord warns that the keyboard key would stop working", F(v, "state") = "confirm"
        && F(v, "msg") = "Ctrl+Alt+Shift+F13 is a keyboard key in keyboard-keys.ahk (Top Left Quarter). hotkeys.ahk would take it and that keyboard key would stop working."
        && F(v, "msgKind") = "warn" && RectEq(FrameOf(Editor()), f0), {view: v, editorMoved: !RectEq(FrameOf(Editor()), f0)})
    mark := MarkLog()
    Tap("Escape")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    Check("conflicts: Esc keeps the old key", RowById("SnapKeys/SnapTopHalf").text = "Ctrl+Win+Alt+Up")
    ; F7: F13 alone, Enter: "$F13"
    v := CaptureChord("SnapKeys/SnapBottomHalf", [], "F13")
    Check("conflicts: F13 alone warns that it has no Ctrl, Win or Alt", F(v, "state") = "confirm" && InStr(F(v, "msg"), "F13 has no Ctrl, Win or Alt.") = 1, {view: v})
    mark := MarkLog()
    Tap("Enter")
    WaitView((v) => F(v, "state") = "list", mark, 2000)
    r := RowById("SnapKeys/SnapBottomHalf")
    Check("conflicts: F13 taken as $F13", r.key = "$F13" && r.text = "F13" && r.state = "warning", {key: r.key, text: r.text})
    ; Delete on the current row (Bottom half): back to its default
    mark := MarkLog()
    Tap("Delete")
    WaitView((v) => 1, mark, 1000), Sleep(150)
    r := RowById("SnapKeys/SnapBottomHalf")
    Check("conflicts: Delete puts the row back to its default", r.key = "Down" && r.state = "", {key: r.key})
    ; Reset all: every row back, nothing to apply
    mark := MarkLog()
    ClickButton("reset")
    v := WaitView((v) => F(v, "summary") = "No changes", mark, 2000)
    bad := ""
    for r in Rows()
        if r.key !== r.file || r.state != ""
            bad .= r.id " "
    Check("conflicts: Reset all puts every row back", v != "" && bad = "", {bad: bad})
    mark := MarkLog()
    Tap("Escape"), Sleep(300)
    Check("conflicts: closes at once, the file untouched", !Editor() && FileText(HK) == before)
}

PartLeave() {
    PlaceTarget()
    OpenEditor()
    ; a click on the list outside the card
    if StartCapture("SnapKeys/SnapLeftHalf") {
        mark := MarkLog()
        c := Client()
        ClickAt(c.l + Round(40 * c.k), c.t + Round(60 * c.k))
        v := WaitView((v) => F(v, "state") = "list", mark, 1000)
        ce := LastEv("captureEnd", mark)
        Check("leave: a click outside the card ends the capture, hotkeys back", v != "" && InStr(ce, '"suspended":0'), {end: ce})
    }
    ; another window activated: the capture ends at once, the snap key works on that window
    if StartCapture("SnapKeys/SnapLeftHalf") {
        mark := MarkLog(), t0 := QPC()
        WinActivate(TARGET.Hwnd)
        while LastEv("captureEnd", mark) = "" && QPC() - t0 < 1000
            Sleep(10)
        ms := Round(QPC() - t0)
        ce := LastEv("captureEnd", mark)
        Check("leave: another window activated ends the capture within 200 ms", InStr(ce, '"why":"focus"') && ms <= 200 && InStr(ce, '"suspended":0'), {ms: ms, end: ce})
        res := PressAtTarget(CWA, "Left")
        Check("leave: Ctrl+Win+Alt+Left then snaps that window", res = "left", {result: res})
    }
    ; the idle limit (15 s): nothing pressed
    OpenEditor()
    if StartCapture("SnapKeys/SnapLeftHalf") {
        mark := MarkLog(), t0 := QPC()
        while LastEv("captureEnd", mark) = "" && QPC() - t0 < 17000
            Sleep(50)
        ms := Round(QPC() - t0)
        ce := LastEv("captureEnd", mark)
        Check("leave: 15 s without a key ends the capture", InStr(ce, '"why":"idle"') && ms >= 14500 && ms <= 16500, {ms: ms, end: ce})
    }
    Tap("Escape"), Sleep(300)
    ; ten openings: the editor's own time from the key's handler to the window on the screen
    times := []
    loop 10 {
        mark := MarkLog()
        OpenEditor()
        o := LastEv("open", mark)
        times.Push(Float(F(o, "ms")))
        Tap("Escape"), Sleep(250)
    }
    Check("leave: ten openings, each under 300 ms", Max(times*) < 300, {median: MedianOf(times), worst: Max(times*)})
}

MedianOf(arr) {
    a := arr.Clone()
    loop a.Length - 1 {
        i := A_Index + 1, v := a[i], k := i - 1
        while k >= 1 && a[k] > v
            a[k + 1] := a[k], k--
        a[k + 1] := v
    }
    n := a.Length
    return n ? Round(Mod(n, 2) ? a[(n + 1) // 2] : (a[n // 2] + a[n // 2 + 1]) / 2, 1) : -1
}

PartBadFile() {
    pid := MAIN_PID
    broken := Replaced(SHIPPED_TEXT, 'Snap.Notify := "problems"', 'Snap.Notify := "problems')
    WriteText(HK, broken)
    PlaceTarget()
    OpenEditor()
    v := View()
    Check("badfile: the banner says the file changed after the start", InStr(F(v, "banner"), "hotkeys.ahk was changed after the script started") = 1, {banner: F(v, "banner")})
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog()
    ClickButton("apply")
    v := WaitView((v) => InStr(F(v, "banner"), "AutoHotkey does not accept"), mark, 4000)
    Check("badfile: the check fails and the banner quotes AutoHotkey's error with its line", RegExMatch(F(v, "banner")
        , "^AutoHotkey does not accept the new hotkeys\.ahk, so it was put back as it was: hotkeys\.ahk \(\d+\): "), {banner: F(v, "banner")})
    Check("badfile: the file is put back (the broken file, byte for byte)", FileText(HK) == broken)
    Check("badfile: same process", FindMain() = pid)
    Check("badfile: the change is still pending", RowById("SnapKeys/SnapLeftHalf").state = "changed")
    Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(80), Tap("Enter"), Sleep(300)
    res := PressAtTarget(CWA, "Left")
    Check("badfile: the old Ctrl+Win+Alt+Left still works", res = "left", {result: res})
}

; keyboard-keys.ahk is not the editor's file, but main.ahk includes it, so AutoHotkey's check of the script
; fails on a mistake there too: the banner must name that file, not blame hotkeys.ahk
PartBadKeys() {
    pid := MAIN_PID
    try {
        WriteText(KK, Replaced(Decode(KK_SHIPPED), '["^!+F13",', '["^!+F13,'))
        PlaceTarget()
        OpenEditor()
        CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
        WaitView((v) => F(v, "state") = "list", 0, 2000)
        mark := MarkLog()
        ClickButton("apply")
        v := WaitView((v) => InStr(F(v, "banner"), "AutoHotkey does not accept"), mark, 4000)
        Check("badkeys: the check fails and the banner names keyboard-keys.ahk with AutoHotkey's error and its line", RegExMatch(F(v, "banner")
            , "^AutoHotkey does not accept keyboard-keys\.ahk, so hotkeys\.ahk was put back as it was: keyboard-keys\.ahk \(\d+\): "), {banner: F(v, "banner")})
        Check("badkeys: hotkeys.ahk is put back (the shipped bytes)", FileText(HK) == SHIPPED_TEXT)
        Check("badkeys: same process", FindMain() = pid)
        Check("badkeys: the change is still pending", RowById("SnapKeys/SnapLeftHalf").state = "changed")
        Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(80), Tap("Enter"), Sleep(300)
    } finally
        WriteBytes(KK, KK_SHIPPED)
    Check("badkeys: keyboard-keys.ahk is put back", Decode(ReadBytes(KK)) == Decode(KK_SHIPPED))
}

; A load-time warning (a name that is never assigned) is a message box by default, even under /Validate: the
; check must report it as a refusal, well inside its 5 s limit, and leave no AutoHotkey process or box behind
PartWarnKeys() {
    pid := MAIN_PID
    try {
        WriteText(KK, Decode(KK_SHIPPED) "`nEditorWarnProbe() {`n    return editorWarnNeverAssigned`n}`n")
        PlaceTarget()
        OpenEditor()
        CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
        WaitView((v) => F(v, "state") = "list", 0, 2000)
        mark := MarkLog()
        t0 := QPC()
        ClickButton("apply")
        v := WaitView((v) => InStr(F(v, "banner"), "AutoHotkey does not accept"), mark, 9000)
        ms := Round(QPC() - t0)
        Check("warnkeys: the check fails on the warning and the banner names keyboard-keys.ahk, the line and the name", RegExMatch(F(v, "banner")
            , "^AutoHotkey does not accept keyboard-keys\.ahk, so hotkeys\.ahk was put back as it was: keyboard-keys\.ahk \(\d+\): Warning: .*editorWarnNeverAssigned"), {banner: F(v, "banner")})
        Check("warnkeys: the check answered, it did not run into its 5 s limit", ms < 4000 && !InStr(F(v, "banner"), "took more than"), {ms: ms})
        Sleep(300)
        ; the checking AutoHotkey is a grandchild (through cmd): found by its command line
        left := []
        for p in ComObjGet("winmgmts:").ExecQuery("Select ProcessId from Win32_Process where Name like 'AutoHotkey%' and CommandLine like '%/Validate%'")
            left.Push(p.ProcessId)
        Check("warnkeys: no checking AutoHotkey process (with its warning box) is left", left.Length = 0, {left: left.Length})
        for k in left
            try ProcessClose(k)
        Check("warnkeys: hotkeys.ahk is put back (the shipped bytes)", FileText(HK) == SHIPPED_TEXT)
        Check("warnkeys: same process", FindMain() = pid)
        Check("warnkeys: the change is still pending", RowById("SnapKeys/SnapLeftHalf").state = "changed")
        Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(80), Tap("Enter"), Sleep(300)
    } finally
        WriteBytes(KK, KK_SHIPPED)
    Check("warnkeys: keyboard-keys.ahk is put back", Decode(ReadBytes(KK)) == Decode(KK_SHIPPED))
}

PartStartFail() {
    flag := ROOT "\run\throw-once"
    try FileDelete(flag)
    fixture := Replaced(SHIPPED_TEXT, "; ---- shortcut editor ---", 'if FileExist(A_ScriptDir "\run\throw-once") {`n    FileDelete(A_ScriptDir "\run\throw-once")`n    throw Error("test: thrown once at start")`n}`n`n; ---- shortcut editor ---')
    WriteText(HK, fixture)
    StartMain()
    pid1 := MAIN_PID
    FileAppend("", flag)
    PlaceTarget()
    OpenEditor()
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog(), t0 := QPC()
    ClickButton("apply")
    ; the second instance throws, puts the backup back and starts a third
    pids := Map(pid1, 1), opened := ""
    while QPC() - t0 < 8000 {
        if FindMain()
            pids[MAIN_PID] := 1
        if (opened := LastEv("view", mark)) != "" && InStr(F(opened, "banner"), "did not load")
            break
        Sleep(30)
    }
    v := LastEv("view", mark)
    Check("startfail: the third instance shows the 'did not load' banner", F(v, "banner") = "The new shortcuts did not load (test: thrown once at start), so hotkeys.ahk was put back as it was."
        , {banner: F(v, "banner"), instances: pids.Count})
    Check("startfail: the file is the one before the Apply", FileText(HK) == fixture)
    Check("startfail: the rollback was done by the new instance", InStr(FileRead(EDLOG, "UTF-8"), '"ev":"rollback","by":"new"'))
    Check("startfail: no AutoHotkey error box", !WinExist("ahk_class #32770 ahk_pid " MAIN_PID))
    Check("startfail: the flag was used", !FileExist(flag))
    if Editor()
        Tap("Escape"), Sleep(200)
    res := PressAtTarget(CWA, "Left")
    Check("startfail: the old Ctrl+Win+Alt+Left works", res = "left", {result: res})
}

PartReadOnly() {
    fixture := Replaced(SHIPPED_TEXT, '    ["Right",   SnapRightHalf],', '    [MyRightKey, SnapRightHalf],')
    fixture := Replaced(fixture, "SnapModifier := ", 'MyRightKey := "Right"`nSnapModifier := ')
    WriteText(HK, fixture)
    StartMain()
    PlaceTarget()
    OpenEditor()
    rws := Rows(), ro := ""
    for i, r in rws
        if r.label = "[MyRightKey, SnapRightHalf],"
            ro := r, roIdx := i
    Check("readonly: the hand-written row is listed read-only, in its place, with the reason", IsObject(ro) && ro.editable = 0 && ro.state = "read-only"
        && RegExMatch(ro.why, "^line \d+ is written in a form the editor does not change$") && rws[roIdx - 1].label = "Left half", {row: IsObject(ro) ? ro.why : "missing"})
    n := 0
    for r in rws
        n += r.editable
    Check("readonly: every other row editable, no banner", n = rws.Length - 1 && F(View(), "banner") = "", {editable: n, banner: F(View(), "banner")})
    ; Enter on it: nothing
    Tap("Home"), Tap("Down", roIdx - 1)
    mark := MarkLog()
    Tap("Enter"), Sleep(400)
    Check("readonly: Enter on it starts no capture", F(View(), "state") = "list" && LastEv("capture", mark) = "")
    pid := MAIN_PID
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog(), t0 := QPC()
    ClickButton("apply")
    ms := WaitRestart(pid, mark, t0)
    want := Replaced(fixture, '    ["Left",    SnapLeftHalf],', '    ["q",       SnapLeftHalf],')
    Check("readonly: Apply changes that one line, the read-only line untouched", ms >= 0 && FileText(HK) == want, {diff: J(LineDiff(want, FileText(HK)))})
}

; ================================================================ files the editor did not expect

ApplyLeftQ(&pid, &mark, &t0) {
    pid := MAIN_PID
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog(), t0 := QPC()
    ClickButton("apply")
}

PartBom() {
    bom := Buffer(SHIPPED.Size + 3, 0)
    NumPut("uchar", 0xEF, "uchar", 0xBB, "uchar", 0xBF, bom)
    DllCall("RtlMoveMemory", "ptr", bom.Ptr + 3, "ptr", SHIPPED, "uptr", SHIPPED.Size)
    WriteBytes(HK, bom)
    StartMain()
    PlaceTarget()
    OpenEditor()
    rws := Rows(), n := 0
    for r in rws
        n += r.editable
    v := View()
    Check("bom: a file with a byte order mark is read: 44 rows, every one editable, no banner", rws.Length = 44 && n = 44 && F(v, "banner") = ""
        , {rows: rws.Length, editable: n, banner: F(v, "banner")})
    ApplyLeftQ(&pid, &mark, &t0)
    ms := WaitRestart(pid, mark, t0)
    b := ReadBytes(HK)
    want := Replaced(SHIPPED_TEXT, '    ["Left",    SnapLeftHalf],', '    ["q",       SnapLeftHalf],')
    Check("bom: Apply keeps the byte order mark and changes that one line", ms >= 0 && IsObject(b) && b.Size > 3 && NumGet(b, 0, "uchar") = 0xEF
        && NumGet(b, 1, "uchar") = 0xBB && NumGet(b, 2, "uchar") = 0xBF && Decode(b) == Chr(0xFEFF) want, {ms: ms})
}

PartRoFile() {
    PlaceTarget()
    OpenEditor()
    FileSetAttrib("+R", HK)
    try {
        ApplyLeftQ(&pid, &mark, &t0)
        v := WaitView((v) => InStr(F(v, "banner"), "Could not write"), mark, 3000)
        Check("rofile: Apply on a read-only hotkeys.ahk says it could not write it; nothing changed, same process"
            , F(v, "banner") = "Could not write hotkeys.ahk (Access is denied). Nothing was changed." && FileText(HK) == SHIPPED_TEXT && FindMain() = pid, {banner: F(v, "banner")})
        Check("rofile: hotkeys.ahk.bak is not read-only", FileExist(HK ".bak") && !InStr(FileGetAttrib(HK ".bak"), "R")
            , {attrib: FileExist(HK ".bak") ? FileGetAttrib(HK ".bak") : "none"})
    } finally
        FileSetAttrib("-R", HK)
    mark := MarkLog(), t0 := QPC()
    ClickButton("apply")
    ms := WaitRestart(pid, mark, t0)
    want := Replaced(SHIPPED_TEXT, '    ["Left",    SnapLeftHalf],', '    ["q",       SnapLeftHalf],')
    Check("rofile: the attribute cleared, Apply again: written, the script restarted", ms >= 0 && FileText(HK) == want, {ms: ms})
}

PartChanged() {
    PlaceTarget()
    OpenEditor()
    pid := MAIN_PID
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    mark := MarkLog()
    Tap("End")
    last := RowIndex("editor")
    Check("changed: the current row is the last one", WaitView((v) => F(v, "cur") = "row:" last, mark, 2000) != "", {last: last})
    shorter := Replaced(SHIPPED_TEXT, '    ["Enter",   SnapFull],`n', "")
    WriteText(HK, shorter)
    mark := MarkLog()
    ClickButton("apply")
    v := WaitView((v) => InStr(F(v, "banner"), "hotkeys.ahk was changed by another program"), mark, 3000)
    Sleep(300)
    Check("changed: Apply reads the file again and says so, nothing written, same process", v != "" && FileText(HK) == shorter && FindMain() = pid
        && !FileExist(HK ".bak"), {banner: F(v, "banner")})
    Check("changed: no AutoHotkey error box", !WinExist("ahk_class #32770 ahk_pid " pid))
    v := View(), now := RowIndex("editor")
    Check("changed: the current row is the same row (by id) in the shorter list", now = last - 1 && F(v, "cur") = "row:" now, {cur: F(v, "cur"), want: now})
    Check("changed: the pending change is kept", RowById("SnapKeys/SnapLeftHalf").state = "changed")
}

; AutoHotkey processes started by pid (this test's main.ahk): [pid]
ChildrenOf(parent) {
    out := []
    snap := DllCall("CreateToolhelp32Snapshot", "uint", 2, "uint", 0, "ptr")
    pe := Buffer(568, 0), NumPut("uint", 568, pe)
    if DllCall("Process32FirstW", "ptr", snap, "ptr", pe)
        loop {
            if NumGet(pe, 32, "uint") = parent && StrGet(pe.Ptr + 44, 260, "UTF-16") = "AutoHotkey64.exe"
                out.Push(NumGet(pe, 8, "uint"))
        } until !DllCall("Process32NextW", "ptr", snap, "ptr", pe)
    DllCall("CloseHandle", "ptr", snap)
    return out
}

StartMainNoValidate() {
    EnvSet("SNAP_EDITOR_VALIDATE", "0")
    try
        StartMain()
    finally
        EnvSet("SNAP_EDITOR_VALIDATE")
}

PartNoValidate() {
    StartMainNoValidate()
    broken := Replaced(SHIPPED_TEXT, 'Snap.Notify := "problems"', 'Snap.Notify := "problems')
    WriteText(HK, broken)
    PlaceTarget()
    OpenEditor()
    ApplyLeftQ(&pid, &mark, &t0)
    v := WaitView((v) => InStr(F(v, "banner"), "The script did not restart"), mark, 12000)
    ms := Round(QPC() - t0)
    Check("novalidate: the new instance does not load; after 3 s the old one puts the backup back", F(v, "banner") = "The script did not restart, so hotkeys.ahk was put back as it was."
        && ms >= 2900, {banner: F(v, "banner"), ms: ms})
    Check("novalidate: the file is the broken one again, byte for byte; same process", FileText(HK) == broken && FindMain() = pid)
    rb := LastEv("rollback", mark)
    Check("novalidate: the roll-back was done by the old instance", InStr(rb, '"by":"old"') && InStr(rb, '"putBack":"ok"'), {log: rb})
    kids := ChildrenOf(pid), boxes := 0
    for k in kids {
        boxes += WinExist("ahk_pid " k) ? 1 : 0
        ProcessClose(k)
    }
    Check("novalidate: the new instance was showing AutoHotkey's error box (closed now)", boxes >= 1, {children: kids.Length})
    Check("novalidate: the change is still pending", RowById("SnapKeys/SnapLeftHalf").state = "changed")
}

; a file of n assignments, #Included by hotkeys.ahk: only to make loading the script slow
SlowInclude(n) {
    path := ROOT "\run\slow-include.ahk"
    buf := ""
    VarSetStrCapacity(&buf, n * 24)
    loop n
        buf .= "slowVar" A_Index " := " A_Index "`n"
    try FileDelete(path)
    FileAppend(buf, path, "UTF-8-RAW")
    return path
}

; How long a script with that include takes to load: /Validate of the real main.ahk, in ms
LoadMs() {
    t0 := QPC()
    RunWait('"' A_AhkPath '" /Validate "' ROOT '\main.ahk"', , "Hide")
    return Round(QPC() - t0)
}

PartSlowLoad() {
    StartMainNoValidate()
    n := 200000, ms := 0
    loop 4 {
        inc := SlowInclude(n)
        slow := Replaced(SHIPPED_TEXT, "; ---- shortcut editor ---", "#Include *i " inc "`n`n; ---- shortcut editor ---")
        WriteText(HK, slow)
        ms := LoadMs()
        if ms >= 4500
            break
        n := Round(n * Max(2, 5000 / Max(ms, 1)))
    }
    Check("slowload: the script now takes more than 4.5 s to load", ms >= 4500, {lines: n, loadMs: ms})
    PlaceTarget()
    OpenEditor()
    ApplyLeftQ(&pid, &mark, &t0)
    ms := WaitRestart(pid, mark, t0, 40000)
    want := Replaced(slow, '    ["Left",    SnapLeftHalf],', '    ["q",       SnapLeftHalf],')
    Check("slowload: the new instance replaced the old one after more than 3 s", ms >= 3000, {ms: ms})
    Check("slowload: the file keeps the new key (no roll-back by the old instance)", FileText(HK) == want && LastEv("rollback", mark) = ""
        , {rollback: LastEv("rollback", mark)})
    res := PressAtTarget(CWA, "q")
    Check("slowload: Ctrl+Win+Alt+Q snaps", res = "left", {result: res})
    try FileDelete(ROOT "\run\slow-include.ahk")
}

; ================================================================ the README's pictures

PartShots() {
    HideTarget()
    CloseApps()
    outDir := ROOT "\out"
    wa := WorkAreaOf().wa
    Park() => MouseMove(wa.r - 2, wa.t + 2, 0)
    ; the editor's frame and 40 px of wallpaper around it: the README shows the window near its real size
    Shot(name) {
        Park(), Sleep(500)
        StopFlashing()
        Sleep(300)
        f := FrameOf(Editor())
        sw := DllCall("GetSystemMetrics", "int", 0), sh := DllCall("GetSystemMetrics", "int", 1)
        l := Max(f.l - 40, 0), t := Max(f.t - 40, 0), r := Min(f.r + 40, sw), b := Min(f.b + 40, sh)
        SaveScreenPng(outDir "\" name, l, t, r - l, b - t)
    }
    Park()
    OpenEditor()
    Shot("shortcuts-1-list.png")
    ; the card with Ctrl+Win held, on a row that is already changed (so the card offers Use default)
    CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    if StartCapture("SnapKeys/SnapLeftHalf") {
        mark := MarkLog()
        Down("Ctrl"), Sleep(60), Down("LWin"), Sleep(200)
        WaitView((v) => InStr(F(v, "big"), "Ctrl+Win+..."), mark, 1500)
        Shot("shortcuts-2-capture.png")
        Up("LWin"), Sleep(60), Up("Ctrl"), Sleep(200)
        Tap("Escape")
        WaitView((v) => F(v, "state") = "list", mark, 2000)
    }
    Tap("Delete"), Sleep(200)
    Check("shots: Delete put Left half back", RowById("SnapKeys/SnapLeftHalf").state = "")
    ; Win+D on Left third: the warning
    v := CaptureChord("SnapKeys/SnapLeftThird", ["LWin"], "d")
    if F(v, "state") = "confirm"
        Shot("shortcuts-3-warning.png")
    Tap("Escape")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    ; ready to apply: the picker on Ctrl+Win+Alt+P, the list scrolled to its end
    CaptureChord("picker", CWA, "p")
    WaitView((v) => F(v, "state") = "list", 0, 2000)
    Tap("End"), Sleep(100), Tap("Up", 7)
    v := WaitView((v) => F(v, "cur") = "row:" RowIndex("picker"), 0, 2000)
    if Check("shots: one change, Apply on", F(v, "apply") = "1" && F(v, "summary") = "1 changed", {summary: F(v, "summary")})
        Shot("shortcuts-4-apply.png")
    Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(80), Tap("Enter"), Sleep(300)
    ; dark: Windows' app theme to dark for the picture, put back afterwards
    key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    old := RegRead(key, "AppsUseLightTheme", 1)
    RegWrite(0, "REG_DWORD", key, "AppsUseLightTheme")
    try {
        Sleep(1000)
        Park()
        OpenEditor()
        CaptureChord("SnapKeys/SnapLeftHalf", CWA, "q")
        WaitView((v) => F(v, "state") = "list", 0, 2000)
        CaptureChord("SnapKeys/SnapCenterThird", CWA, "g")
        Tap("Enter")
        WaitView((v) => F(v, "state") = "list", 0, 2000)
        Tap("Home"), Tap("Down", RowIndex("SnapKeys/SnapCenterThird") - 1)
        Shot("shortcuts-5-dark.png")
        Tap("Escape"), Sleep(150), Tap("Tab"), Sleep(80), Tap("Enter"), Sleep(300)
    } finally {
        RegWrite(old, "REG_DWORD", key, "AppsUseLightTheme")
        Sleep(1000)
    }
    Out({shots: "shortcuts-1-list.png shortcuts-2-capture.png shortcuts-3-warning.png shortcuts-4-apply.png shortcuts-5-dark.png"})
}

CloseApps() {
    RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" close > C:\ahk-gordon\run\apps-close.log 2>&1"', , "Hide")
    Sleep(500)
}

; FLASHW_STOP on every visible top-level window: a taskbar button that "wants attention" is drawn red
StopFlashing() {
    Stop(w) {
        fi := Buffer(32, 0)
        NumPut("uint", 32, fi, 0), NumPut("ptr", w, fi, 8), NumPut("uint", 0, fi, 16)
        DllCall("FlashWindowEx", "ptr", fi)
    }
    for h in WinGetList() {
        Stop(h)
        try for c in WinGetControlsHwnd("ahk_id " h)                            ; a packaged app's CoreWindow
            Stop(c)
    }
}
