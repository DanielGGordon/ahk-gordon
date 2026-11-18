#Requires AutoHotkey v2.0
#SingleInstance Off
; reload-probe.ahk -- the measurement behind docs/shortcut-editor-design.md section 8: what AutoHotkey
; v2.0.30 does when a script rewrites one of its own #Include files and starts itself again, when the new
; file is fine, has a syntax error, or has a key name that only fails when the Hotkey call runs.
;
;   test/vm.sh run reload-probe.ahk            every scenario; one JSON line each
;
; It builds a sandbox in C:\ahk-gordon\run\reload-probe: main.ahk (#SingleInstance Force, an OnError that is
; armed while the script starts, #Include keys.ahk) and four variants of keys.ahk. Started with apply=<variant>,
; that main.ahk does what the editor's Apply will do: keep keys.ahk as keys.ahk.bak, write the variant,
; check it with `AutoHotkey64.exe /ErrorStdOut /Validate main.ahk`, start itself again with /restart, and
; put the backup back when the check fails, when it is still alive three seconds later, or (in the new
; instance) when an error is thrown while it starts. novalidate skips the check; plain uses Reload().
; Not a pass / fail test. Only this probe's own processes are stopped (found by their command line).
#Include lib\winprobe.ahk
DIR := "C:\ahk-gordon\run\reload-probe"
LOGF := DIR "\log.jsonl"
DirCreate(DIR)

MAIN := '
(`
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
LOGF := A_ScriptDir "\log.jsonl"
Say(s) => FileAppend('{"t":' A_TickCount ',"pid":' ProcessExist() ',' s '}`n', LOGF, "UTF-8-RAW")
ARGS := ""
for a in A_Args
    ARGS .= a " "
STARTING := true
OnError(StartError)
StartError(e, mode) {
    global STARTING
    if !STARTING
        return 0
    Say('"ev":"start-error","msg":"' StrReplace(e.Message, '"', "'") '","what":"' e.What '","extra":"' StrReplace(e.Extra, '"', "'") '","file":"' StrReplace(e.File, "\", "/") '","line":' e.Line)
    if InStr(ARGS, "applied") && FileExist(A_ScriptDir "\keys.ahk.bak") {
        FileCopy(A_ScriptDir "\keys.ahk.bak", A_ScriptDir "\keys.ahk", 1)
        Say('"ev":"rolled-back-by-new-instance"')
        Run('"' A_AhkPath '" /restart "' A_ScriptFullPath '" rolledback')
        ExitApp()
    }
    return 1
}
#Include keys.ahk
STARTING := false
Say('"ev":"started","args":"' Trim(ARGS) '","keys":"' KEYS '"')
if RegExMatch(ARGS, "apply=(\w+)", &m)
    SetTimer(Apply.Bind(m[1]), -400)

Apply(variant) {
    keys := A_ScriptDir "\keys.ahk"
    FileCopy(keys, keys ".bak", 1)
    FileCopy(A_ScriptDir "\variant-" variant ".ahk", keys, 1)
    if !InStr(ARGS, "novalidate") {
        t := A_TickCount, err := A_ScriptDir "\validate.txt"
        code := RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut=UTF-8 /Validate "' A_ScriptFullPath '" 2> "' err '""', , "Hide")
        msg := ""
        try msg := StrReplace(StrReplace(StrReplace(Trim(FileRead(err, "UTF-8"), " `r`n"), "`r", ""), "`n", " | "), '"', "'")
        Say('"ev":"validate","code":' code ',"ms":' (A_TickCount - t) ',"stderr":"' StrReplace(msg, "\", "/") '"')
        if code != 0 {
            FileCopy(keys ".bak", keys, 1)
            Say('"ev":"rolled-back-after-validate"')
            return
        }
    }
    Say('"ev":"restarting","how":"' (InStr(ARGS, "plain") ? "Reload()" : "/restart") '"')
    SetTimer(StillAlive, -3000)
    if InStr(ARGS, "plain")
        Reload()
    else
        Run('"' A_AhkPath '" /restart "' A_ScriptFullPath '" applied')
}

StillAlive() {
    Say('"ev":"still-alive-3s-after-restart"')
    FileCopy(A_ScriptDir "\keys.ahk.bak", A_ScriptDir "\keys.ahk", 1)
    Say('"ev":"rolled-back-by-old-instance"')
}
)'

VARIANTS := Map(
    "good1", 'KEYS := "good1"`nHotkey("^#!F11", (*) => 0)`n',
    "good2", 'KEYS := "good2"`nHotkey("^#!F12", (*) => 0)`n',
    "syntax", 'KEYS := "syntax"`nTABLE := [`n    ["F11", 1],`n    ["F12, 2],`n]`n',
    "runtime", 'KEYS := "runtime"`nHotkey("^#!Lefft", (*) => 0)`n',
    "semicolon", 'KEYS := "semicolon"`nTABLE := [`n    [";",  1],     `; the key itself`n    ["x",  2],`n]`n',
    "spacesemi", 'KEYS := "spacesemi"`nTABLE := [`n    ["a `; b", 1],`n]`n')

Put(path, text) {
    try FileDelete(path)
    FileAppend(text, path, "UTF-8-RAW")
}

; this probe's own processes: AutoHotkey running the sandbox's main.ahk
Mine() {
    pids := []
    for p in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, CommandLine from Win32_Process where Name like 'AutoHotkey%'")
        try if InStr(p.CommandLine, "reload-probe\main.ahk")
            pids.Push(p.ProcessId)
    return pids
}

StopMine() {
    for pid in Mine()
        try ProcessClose(pid)
    Sleep(200)
}

; the dialogs my processes are showing: "title: first line of text"
OpenDialogs() {
    s := ""
    for pid in Mine()
        for h in WinGetList("ahk_class #32770 ahk_pid " pid) {
            txt := ""
            try txt := StrReplace(SubStr(WinGetText(h), 1, 160), "`r`n", " | ")
            s .= (s = "" ? "" : " // ") WinGetTitle(h) ": " StrReplace(txt, "`n", " | ")
        }
    return s
}

Scenario(name, args, waitMs := 6500) {
    StopMine()
    Put(DIR "\main.ahk", MAIN)
    for v, text in VARIANTS
        Put(DIR "\variant-" v ".ahk", text)
    Put(DIR "\keys.ahk", VARIANTS["good1"])
    for f in ["\log.jsonl", "\keys.ahk.bak", "\validate.txt"]
        try FileDelete(DIR f)
    Run('"' A_AhkPath '" "' DIR '\main.ahk" ' args)
    t0 := A_TickCount, dialogs := ""
    while A_TickCount - t0 < waitMs {
        Sleep(250)
        if (d := OpenDialogs()) != ""
            dialogs := d
    }
    events := "", pidsInLog := Map(), tRestart := 0, tStarted := 0
    try for L in StrSplit(RTrim(FileRead(LOGF, "UTF-8"), "`n"), "`n") {
        if !RegExMatch(L, '"t":(\d+),"pid":(\d+),"ev":"([^"]+)"', &m)
            continue
        pidsInLog[m[2]] := 1
        more := ""
        if RegExMatch(L, '"(?:keys|code|msg|args)":"?([^",}]*)', &x)
            more := "(" x[1] ")"
        if m[3] = "validate" && RegExMatch(L, '"ms":(\d+),"stderr":"([^"]*)"', &v)
            more := "(code " x[1] ", " v[1] " ms" (v[2] = "" ? "" : ", " v[2]) ")"
        if m[3] = "start-error" && RegExMatch(L, '"msg":"([^"]*)".*"extra":"([^"]*)"', &v)
            more := "(" v[1] " " v[2] ")"
        if m[3] = "restarting"
            tRestart := Integer(m[1])
        if m[3] = "started" && tRestart && !tStarted
            tStarted := Integer(m[1])
        events .= (events = "" ? "" : " > ") m[3] more
    }
    alive := Mine()
    keysNow := ""
    try RegExMatch(FileRead(DIR "\keys.ahk", "UTF-8"), 'KEYS := "(\w+)"', &k), keysNow := k[1]
    Out({scenario: name, args: args, events: events, instancesSeen: pidsInLog.Count, aliveAtEnd: alive.Length
        , keysFileAtEnd: keysNow, dialogs: dialogs, restartMs: tStarted ? tStarted - tRestart : -1})
    StopMine()
}

Scenario("a good change", "apply=good2")
Scenario("syntax error, validated first", "apply=syntax")
Scenario("syntax error, not validated, /restart", "apply=syntax novalidate")
Scenario("syntax error, not validated, Reload()", "apply=syntax novalidate plain")
Scenario("bad key name (runtime), validated first", "apply=runtime")
Scenario("bad key name (runtime), Reload()", "apply=runtime plain")
Scenario("a key that is a semicolon, then a comment", "apply=semicolon")
Scenario("a string with space-semicolon in it", "apply=spacesemi")
try DirDelete(DIR, true)
ExitApp(0)
