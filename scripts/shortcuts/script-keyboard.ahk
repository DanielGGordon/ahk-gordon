#Requires AutoHotkey v2.0
; script-keyboard.ahk -- binds script-keys.ahk: the keys of the scripts in scripts\ (one file per script, one
; function Script_<Name> in it; the convention is scripts\README.md). Keymap Studio puts these chords on the
; keyboards' keys; its AHK forge writes new scripts and their rows.
;
;   #Include scripts\shortcuts\script-keyboard.ahk        ; in main.ahk, with the other libraries
;   ScriptKeysBind(ScriptKeys)              ; the last line of script-keys.ahk, which main.ahk includes last
;
; Unlike keyboard-keys.ahk, every row stands on its own: a bad row is skipped and named in a tooltip, and the
; other rows are still bound. A chord that hotkeys.ahk or keyboard-keys.ahk already binds stays theirs. A bound
; row is recorded in Shortcut.Keyboard, so the shortcut editor warns before a row of hotkeys.ahk takes it.
;
; Every press runs the function through _ScriptRun: an exception becomes a tray notification instead of
; AutoHotkey's error box, and with the environment variable AHK_SCRIPT_LOG set (the test VM only) each run is
; one JSON line in that file: {"script":"PauseChrome","at":"2026-12-07T10:00:00.123","ok":1}, and each
; ScriptKeysBind one more: {"bind":"script-keys.ahk","at":"...","rows":2,"bound":2,"skipped":""}.
#Include %A_LineFile%\..\..\..\lib\shortcut.ahk

class ScriptKeyboard {
    static Skipped := []             ; [{key, reason}]: rows the last ScriptKeysBind left out
    static Bound := []               ; [{key, name}]: rows the last ScriptKeysBind bound (name = Script_<Name>)
    static Message := ""             ; the tooltip that named the skipped rows; "" when none was skipped
    static Notify := true            ; false = no tooltip (tests)
    static LogFile := ""             ; AHK_SCRIPT_LOG, read at the first bind
    static Calls := 0                ; ScriptKeysBind calls so far: 1 once script-keys.ahk ran (lib\update.ahk waits for it)

    ; why a row cannot be bound, or "" when it can. `seen`: Id -> row number of the rows bound before it
    static RowProblem(row, seen) {
        if !(row is Array) || row.Length != 2 || !(row[1] is String) || !(row[2] is Func)
            return "not [key, function]"
        if SubStr(row[2].Name, 1, 7) != "Script_" || StrLen(row[2].Name) < 8
            return row[2].Name " is not a Script_ function"
        p := Shortcut.Parse(row[1])
        if !(p.ok && p.own && p.mods != "")
            return "a key here needs its own modifiers and a key AutoHotkey knows"
        id := Shortcut.Id(row[1])
        if seen.Has(id)
            return "also row " seen[id]
        for hk in Shortcut.Bound
            if Shortcut.Id(hk) = id
                return "already a shortcut in hotkeys.ahk"
        if Shortcut.Keyboard.Has(id) || Shortcut.KeyboardSkipped.Has(id)
            return "already a key in keyboard-keys.ahk"
        return ""
    }
}

; Bind a table of [key, Script_<Name>] rows (script-keys.ahk). Each row on its own: a row that is not
; [String, Func], whose function is not a Script_ function, whose key has no modifiers of its own or is unknown,
; that repeats an earlier row's chord, or whose chord hotkeys.ahk or keyboard-keys.ahk already binds is skipped;
; the skipped rows are named in one tooltip for 3 s.
ScriptKeysBind(table) {
    ScriptKeyboard.Skipped := [], ScriptKeyboard.Bound := [], ScriptKeyboard.Message := ""
    ScriptKeyboard.Calls++
    if ScriptKeyboard.LogFile = ""
        ScriptKeyboard.LogFile := EnvGet("AHK_SCRIPT_LOG")
    seen := Map()
    for i, row in table {
        why := ScriptKeyboard.RowProblem(row, seen)
        if why != "" {
            key := row is Array && row.Length >= 1 && row[1] is String ? row[1] : "row " i
            ScriptKeyboard.Skipped.Push({key: key, reason: why})
            continue
        }
        key := row[1], fn := row[2]
        try
            Hotkey(key, _ScriptHotkey(fn))
        catch as e {
            ScriptKeyboard.Skipped.Push({key: key, reason: "AutoHotkey refused it: " e.Message})
            continue
        }
        seen[Shortcut.Id(key)] := i
        Shortcut.RegisterKeyboard(key, fn.Name)
        ScriptKeyboard.Bound.Push({key: key, name: fn.Name})
    }
    n := ScriptKeyboard.Skipped.Length
    if n {
        s := ScriptKeyboard.Skipped[1]
        ScriptKeyboard.Message := "script-keys.ahk: skipped " s.key " (" s.reason ")" (n > 1 ? " and " (n - 1) " more" : "")
        if ScriptKeyboard.Notify {
            ToolTip(ScriptKeyboard.Message, , , 16)
            SetTimer(() => ToolTip(, , , 16), -3000)
        }
    }
    ; the run log also gets one line per bind, so a test can see from outside what was bound and skipped
    if ScriptKeyboard.LogFile != "" {
        all := ""
        for s in ScriptKeyboard.Skipped
            all .= (all = "" ? "" : "; ") s.key " (" s.reason ")"
        at := FormatTime(, "yyyy-MM-ddTHH:mm:ss") "." Format("{:03}", A_MSec)
        try FileAppend('{"bind":"script-keys.ahk","at":"' at '","rows":' table.Length ',"bound":' ScriptKeyboard.Bound.Length
            . ',"skipped":"' _ScriptJson(all) '"}`n', ScriptKeyboard.LogFile, "UTF-8-RAW")
    }
}

; a hotkey callback bound to one function (a closure per row, made outside the loop)
_ScriptHotkey(fn) => (*) => _ScriptRun(fn)

; Run one script function: an exception becomes a tray notification; with AHK_SCRIPT_LOG set, one JSON line
; per run after the function returned or threw.
_ScriptRun(fn) {
    name := SubStr(fn.Name, 8)
    at := FormatTime(, "yyyy-MM-ddTHH:mm:ss") "." Format("{:03}", A_MSec)
    err := ""
    try
        fn()
    catch as e {
        err := e is Error ? (e.Message != "" ? e.Message : Type(e)) : String(e)
        try TrayTip(name " failed: " err, "AHK script", "Iconx")
    }
    if ScriptKeyboard.LogFile != "" {
        line := '{"script":"' _ScriptJson(name) '","at":"' at '","ok":' (err = "" ? 1 : '0,"error":"' _ScriptJson(err) '"') '}'
        try FileAppend(line "`n", ScriptKeyboard.LogFile, "UTF-8-RAW")
    }
}

_ScriptJson(s) {
    s := StrReplace(s, "\", "\\")
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    return RegExReplace(s, "[\x00-\x1F]", " ")
}
