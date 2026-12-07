#Requires AutoHotkey v2.0
; script-test.ahk -- helpers for the behavioural test of one script (test/scripts/<Name>-test.ahk). The test runs
; in its own process while the real main.ahk runs (test/vm.sh main, which sets AHK_SCRIPT_LOG): it presses the
; script's chord like a keyboard would and checks what happened. scripts\README.md has the whole contract.
;
;   #Requires AutoHotkey v2.0
;   #Include ..\lib\script-test.ahk
;   ScriptTestBegin("PauseChrome")
;   ...set up the preconditions...
;   ScriptTestSend("^+#F13")
;   ScriptTestRanOk("PauseChrome")
;   Check("the video is paused", paused, "currentTime " t)
;   ScriptTestEnd()
;
; Output, one JSON line each on stdout: {"check":"<what>","pass":1,"detail":"<text>"} per check, then
; {"summary":"<Name>-test","checks":N,"fails":M,"pass":0|1}; the exit code is 1 when any check failed.
#SingleInstance Off
#NoTrayIcon

class ScriptTest {
    static Name := "", Checks := 0, Fails := 0, Offset := 0
    static LogFile := ""             ; main.ahk's run log: AHK_SCRIPT_LOG, else C:\ahk-gordon\out\scripts.jsonl

    static Log() {
        if this.LogFile = "" {
            f := EnvGet("AHK_SCRIPT_LOG")
            this.LogFile := f != "" ? f : "C:\ahk-gordon\out\scripts.jsonl"
        }
        return this.LogFile
    }

    ; the run-log lines written after ScriptTestBegin
    static NewLines() {
        txt := ""
        try {
            f := FileOpen(this.Log(), "r", "UTF-8-RAW")
            if f.Length > this.Offset {
                f.Pos := this.Offset
                txt := f.Read()
            }
            f.Close()
        }
        return StrSplit(txt, "`n", "`r")
    }
}

; Start the test of script <name>: remembers where main.ahk's run log ends, so only later runs count.
ScriptTestBegin(name) {
    ScriptTest.Name := name, ScriptTest.Checks := 0, ScriptTest.Fails := 0, ScriptTest.Offset := 0
    try ScriptTest.Offset := FileGetSize(ScriptTest.Log())
}

; Press a chord as a keyboard would: "^+#F13" = Ctrl+Shift+Win+F13 (SendLevel 1, SendEvent).
ScriptTestSend(chord) {
    if !RegExMatch(chord, "^([\^!+#]*)(\w+)$", &m)
        throw ValueError("ScriptTestSend: not a chord: " chord)
    SendLevel(1)
    SendEvent(m[1] "{" m[2] "}")
    SendLevel(0)
}

; A check: within timeoutMs, main.ahk's run log has a line for <name> with "ok":1 written after
; ScriptTestBegin (the chord reached Script_<name> and it returned without throwing).
ScriptTestRanOk(name, timeoutMs := 10000) {
    t0 := A_TickCount, seen := ""
    loop {
        for ln in ScriptTest.NewLines()
            if InStr(ln, '"script":"' name '"') {
                seen := ln
                if InStr(ln, '"ok":1')
                    return Check("Script_" name " ran without an error (run log)", true, ln)
            }
        if A_TickCount - t0 >= timeoutMs
            break
        Sleep(100)
    }
    return Check("Script_" name " ran without an error (run log)", false
        , seen != "" ? seen : "no run of " name " in " ScriptTest.Log() " within " timeoutMs " ms")
}

; One check: prints {"check","pass","detail"}; returns pass.
Check(name, pass, detail := "") {
    ScriptTest.Checks++
    if !pass
        ScriptTest.Fails++
    if IsObject(detail)
        detail := _ScriptTestText(detail)
    FileAppend('{"check":"' _ScriptTestJson(name) '","pass":' (pass ? 1 : 0) ',"detail":"' _ScriptTestJson(String(detail)) '"}`n', "*", "UTF-8")
    return pass
}

; The summary line, then ExitApp: 0 when every check passed, else 1.
ScriptTestEnd() {
    f := ScriptTest.Fails
    FileAppend('{"summary":"' _ScriptTestJson(ScriptTest.Name) '-test","checks":' ScriptTest.Checks ',"fails":' f ',"pass":' (f ? 0 : 1) '}`n', "*", "UTF-8")
    ExitApp(f ? 1 : 0)
}

_ScriptTestText(o) {
    s := ""
    for k, v in (o is Map ? o : o.OwnProps())
        s .= (s = "" ? "" : ", ") k ": " (IsObject(v) ? Type(v) : v)
    return s
}

_ScriptTestJson(s) {
    s := StrReplace(s, "\", "\\")
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    return RegExReplace(s, "[\x00-\x1F]", " ")
}
