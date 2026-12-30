#Requires AutoHotkey v2.0
#SingleInstance Off
; script-keys-test.ahk -- script-keys.ahk, the scripts in scripts\ and their binder (scripts\shortcuts\script-keyboard.ahk) in
; process, no window, no key pressed. Loads what main.ahk loads, in main.ahk's order, so every clash with
; hotkeys.ahk and keyboard-keys.ahk shows. The files are also read as text with the exact grammar Keymap Studio
; and the AHK forge use (scripts\README.md), never with the binder's code.
;
;   test/vm.sh run script-keys-test.ahk              all parts
;   test/vm.sh run script-keys-test.ahk format,bind,body
;
;   format  script-keys.ahk read as text: comments and #Include lines, one opener, only rows, the closer, one
;           ScriptKeysBind call; every include has exactly one row and every row one include; no chord twice;
;           Update on ^+F24; every scripts\<Name>.ahk is included and has the four header lines and the body
;           rules of a script
;   table   the loaded ScriptKeys is the table read as text; at load every row was bound (none skipped), is a
;           live hotkey, is in Shortcut.Keyboard with its function, and no chord is one of hotkeys.ahk's or
;           keyboard-keys.ahk's
;   bind    ScriptKeysBind on made-up tables: each bad row (not [key, function], not a Script_ function, no
;           modifiers of its own, an unknown key, a chord twice, a chord of hotkeys.ahk or keyboard-keys.ahk) is
;           skipped and named while the good rows are bound; _ScriptRun's run log (AHK_SCRIPT_LOG)
;   body    the body rules, version 4 (BodyProblem), on the 54 vectors of the rules text with their verdicts,
;           and the real scripts\Update.ahk and scripts\PauseChrome.ahk
#Include lib\script-test.ahk
#Include ..\lib\snap.ahk
#Include ..\scripts\windows\snap-picker.ahk
#Include ..\lib\snap-split.ahk
#Include ..\scripts\windows\snap-save.ahk
#Include ..\scripts\shortcuts\snap-keyboard.ahk
#Include ..\scripts\shortcuts\shortcut-editor.ahk
#Include ..\scripts\shortcuts\script-keyboard.ahk
#Include ..\lib\update.ahk
#Include ..\lib\clipboard-history.ahk
#Include ..\hotkeys.ahk
#Include ..\keyboard-keys.ahk
#Include ..\script-keys.ahk

LOADED := {skipped: ScriptKeyboard.Skipped.Clone(), bound: ScriptKeyboard.Bound.Clone(), message: ScriptKeyboard.Message}
ROOT := A_ScriptDir "\.."

; the grammar (scripts\README.md; design section 1.2 and 1.3), on lines without their "`r"
NAME_RE := "[A-Z][A-Za-z0-9]{2,39}"
INCLUDE_RE := "^#Include %A_LineFile%\\\.\.\\scripts\\(" NAME_RE ")\.ahk$"
OPENER_RE := "^ScriptKeys := \[$"
ROW_RE := '^    \["(\^?!?\+?#?)(F1[3-9]|F2[0-4])", Script_(' NAME_RE ')\],$'
CLOSER_RE := "^\]$"
BIND_RE := "^ScriptKeysBind\(ScriptKeys\)$"
HEADER_RE := ["^; @label ([^ \t].{0,39})$", "^; @description ([^ \t].{0,199})$", "^; @request (.{0,2000})$", "^; @test (full|none: [^ \t].{0,199})$"]   ; version 4: whitespace is space and tab only, so \S is [^ \t]
FORBIDDEN_RE := "i)(?<![\w.])(ExitApp|Reload|Hotkey|Hotstring|Persistent|Suspend|Pause|A_ScriptHwnd|OnExit|OnError)(?!\w)"   ; body rules version 4, rule 8
CONTROL_RE := "[\x00-\x08\x0B-\x1F\x7F\x{85}\x{2028}\x{2029}]"   ; version 3, rule 0c (\x0D = a lone CR once CRLF is gone; tab and LF are not here)
CLASS_RE := "i)^class[ \t]"                                           ; version 4, rule 11 (space or tab, never \s)
MAX_SCRIPT_BYTES := 40000
NULC := Chr(0xFFFF)   ; stands for one zero byte in a vector (TextBuf)

ScriptTestBegin("script-keys")
parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["format", "table", "bind", "body"]
TEXT_ROWS := ""
for part in parts {
    try {
        switch part {
            case "format": PartFormat()
            case "table":  PartTable()
            case "bind":   PartBind()
            case "body":   PartBody()
            default:       Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error", false, e.Message " " e.Extra " (line " e.Line ")")
}
ScriptTestEnd()

Lines(path) => StrSplit(FileRead(path, "UTF-8"), "`n", "`r")

HotkeyExists(name) {
    try {
        Hotkey(name, , "On")
        return true
    }
    return false
}

; script-keys.ahk read as text: {includes: [names], rows: [{mods, key, name, line}]}; throws "line <n>: <problem>"
ReadScriptKeys(text) {
    lns := StrSplit(text, "`n", "`r")
    if lns.Length && lns[lns.Length] = ""
        lns.Pop()
    includes := [], rows := [], state := "before", binds := 0
    for i, ln in lns {
        switch state {
            case "before":
                if RegExMatch(ln, INCLUDE_RE, &m)
                    includes.Push({name: m[1], line: i})
                else if RegExMatch(ln, OPENER_RE)
                    state := "rows"
                else if !(ln = "" || SubStr(ln, 1, 1) = ";")
                    throw Error("line " i ": only comments, blank lines and #Include lines of scripts\<Name>.ahk may come before the table: " ln)
            case "rows":
                if RegExMatch(ln, CLOSER_RE)
                    state := "after"
                else if RegExMatch(ln, ROW_RE, &m) {
                    if m[1] = ""
                        throw Error("line " i ": a row needs modifiers: " ln)
                    rows.Push({mods: m[1], key: m[2], name: m[3], line: i})
                } else
                    throw Error("line " i ": not a row of the table (four spaces, [`"<mods in the order ^ ! + #>F13..F24`", Script_<Name>],): " ln)
            case "after":
                if RegExMatch(ln, BIND_RE)
                    binds++
                else if RegExMatch(ln, OPENER_RE)
                    throw Error("line " i ": a second table opener")
                else if !(ln = "" || SubStr(ln, 1, 1) = ";")
                    throw Error("line " i ": only comments, blank lines and ScriptKeysBind(ScriptKeys) may come after the table: " ln)
        }
    }
    if state = "before"
        throw Error("no table opener (ScriptKeys := [)")
    if state = "rows"
        throw Error("no table closer (] alone on its line)")
    if binds != 1
        throw Error(binds " ScriptKeysBind(ScriptKeys) lines after the table; exactly one is needed")
    seenInc := Map(), seenRow := Map(), seenChord := Map()
    seenInc.CaseSense := "Off", seenRow.CaseSense := "Off"
    for inc in includes {
        if seenInc.Has(inc.name)
            throw Error("line " inc.line ": scripts\" inc.name ".ahk is included twice")
        seenInc[inc.name] := inc.line
    }
    for r in rows {
        if seenRow.Has(r.name)
            throw Error("line " r.line ": Script_" r.name " has a second row")
        seenRow[r.name] := r.line
        if seenChord.Has(r.mods r.key)
            throw Error("line " r.line ": " r.mods r.key " is also line " seenChord[r.mods r.key])
        seenChord[r.mods r.key] := r.line
        if !seenInc.Has(r.name)
            throw Error("line " r.line ": Script_" r.name " has a row but no #Include line")
    }
    for inc in includes
        if !seenRow.Has(inc.name)
            throw Error("line " inc.line ": scripts\" inc.name ".ahk is included but has no row")
    return {includes: includes, rows: rows}
}

; A script file's real bytes: FileRead(path, "RAW") into a Buffer, never a string. ScriptProblem tests the buffer for
; a zero byte first (AutoHotkey's string functions stop at a NUL, so what follows one would go unchecked, and real
; AutoHotkey runs it: body rules version 4) and only then makes a string with StrGet over the whole buffer, which
; keeps a U+FEFF (FileRead(path, "UTF-8") would strip it).
ReadScript(path) => FileRead(path, "RAW")

; the text of a string as a UTF-8 Buffer; the placeholder NULC (U+FFFF) becomes one zero byte, so a vector can
; carry a NUL as the file would (an AutoHotkey string cannot be trusted to keep one through StrPut)
TextBuf(text) {
    parts := StrSplit(text, NULC)
    size := 0
    for p in parts
        size += StrPut(p, "UTF-8") - 1
    buf := Buffer(size + parts.Length, 0), at := 0                    ; one spare byte for StrPut's own terminator
    for i, p in parts
        at += StrPut(p, buf.Ptr + at, buf.Size - at, "UTF-8")      ; its terminator is the zero byte between two pieces
    buf.Size := size + parts.Length - 1
    return buf
}

; a script file's problem by the rules of design section 1.3 (header and body), or ""; text is the file as
; ReadScript returns it (a Buffer of its bytes). Body rules version 4, "Reading the file into lines": a zero byte
; anywhere is refused first (0c, with its line: the 0x0A bytes before it, plus one), then 0a one leading U+FEFF
; dropped, 0b CRLF to LF, 0c any remaining CR or listed control or line-separator character refused (before the
; header is read), 0d split on LF only.
ScriptProblem(name, buf) {
    if buf.Size > MAX_SCRIPT_BYTES
        return "more than " MAX_SCRIPT_BYTES " bytes"
    lf := 0
    loop buf.Size {
        b := NumGet(buf, A_Index - 1, "UChar")
        if b = 10
            lf++
        else if b = 0
            return "line " (lf + 1) ": control characters are not allowed"
    }
    text := StrGet(buf, buf.Size, "UTF-8")
    if SubStr(text, 1, 1) = Chr(0xFEFF)
        text := SubStr(text, 2)
    text := StrReplace(text, "`r`n", "`n")
    if (at := RegExMatch(text, CONTROL_RE)) {
        StrReplace(SubStr(text, 1, at - 1), "`n", , , &before)
        return "line " (before + 1) ": control characters are not allowed"
    }
    lns := StrSplit(text, "`n")
    if lns.Length < 6
        return "too short for the four header lines, a blank line and the function"
    for i, re in HEADER_RE
        if !RegExMatch(lns[i], re)
            return "line " i ": not the header line " SubStr(re, 2, InStr(re, "(") - 3) "...: " lns[i]
    if Trim(lns[5], " `t") != ""
        return "line 5 must be blank"
    return BodyProblem(name, lns)
}

; The body rules, version 4 (ticket 265): lines 6 to the end of a script, scanned line by line with one number,
; depth. Returns "line <n>: <violation>" for the first violation, or "". lns = the file's lines, split on LF only after ScriptProblem normalised the text.
BodyProblem(name, lns) {
    last := 0
    loop lns.Length - 5
        if LTrim(lns[5 + A_Index], " `t") != ""
            last := 5 + A_Index
    opened := false, depth := 0
    loop lns.Length - 5 {
        i := 5 + A_Index, ln := lns[i], t := LTrim(ln, " `t")
        if t = ""
            continue
        if SubStr(t, 1, 1) = ";"
            continue
        if SubStr(t, 1, 2) = "/*"
            return "line " i ": block comments are not allowed; use `; comments"
        if SubStr(t, 1, 1) = "#"
            return "line " i ": directives are not allowed"
        if SubStr(t, 1, 1) = "(" && !InStr(ln, ")")
            return "line " i ": continuation sections are not allowed"
        if !opened {
            if ln != "Script_" name "(*) {"
                return "line " i ": the first line that is not blank or a comment must be exactly Script_" name "(*) {"
            opened := true
        } else if i != last && !InStr(" `t;", SubStr(ln, 1, 1))
            return "line " i ": every line inside the function starts with a space, a tab or `; (one top-level function only)"
        else if i = last && ln != "}"
            return "line " i ": the last line that is not blank must be exactly }"
        low := 1 << 30                  ; the lowest depth right after a } on this line
        code := ScanLine(ln, &depth, &low, &semi)
        if semi
            return "line " i ": a `; after a space inside a string starts a comment in AutoHotkey; write ```;"
        if i != last && low < 1 && opened && i > 5
            return "line " i ": the function closes before the end of the file"
        if RegExMatch(code, FORBIDDEN_RE, &m)
            return "line " i ": " m[1] " is not allowed in a script"
        if InStr(code, "%")
            return "line " i ": dynamic names (%...%) are not allowed"
        if InStr(code, "::")
            return "line " i ": hotkeys and hotstrings are not allowed"
        if RegExMatch(LTrim(code, " `t"), CLASS_RE)
            return "line " i ": classes are not allowed"
    }
    if !opened
        return "no function Script_" name "(*) {"
    if lns[last] != "}"
        return "line " last ": the last line that is not blank must be exactly }"
    if depth != 0
        return "braces do not balance"
    return ""
}

; One line of a body: depth changes by { and } outside strings and comments (low = the lowest depth reached
; right after a }); returns the code text, each string replaced by one space. semi: a ; inside a string right after a space or tab.
ScanLine(ln, &depth, &low, &semi) {
    semi := false
    code := "", q := "", n := StrLen(ln), k := 1
    while k <= n {
        c := SubStr(ln, k, 1), k++
        if q != "" {
            if c = "``"
                k++
            else if c = q
                q := ""
            else if c = ";" && InStr(" `t", SubStr(ln, k - 2, 1)) {     ; version 4: AutoHotkey cuts the line here even inside quotes
                semi := true
                return code
            }
            continue
        }
        if c = '"' || c = "'" {
            q := c, code .= " "
            continue
        }
        if c = ";" && (k = 2 || InStr(" `t", SubStr(ln, k - 2, 1)))
            break
        code .= c
        if c = "{"
            depth++
        else if c = "}" {
            depth--
            low := Min(low, depth)
        }
    }
    return code
}

PartFormat() {
    global TEXT_ROWS
    text := FileRead(ROOT "\script-keys.ahk", "UTF-8")
    Check("format: script-keys.ahk ends with a newline", SubStr(text, -1) = "`n")
    try
        t := ReadScriptKeys(text)
    catch as e {
        Check("format: script-keys.ahk follows the grammar", false, e.Message)
        return
    }
    TEXT_ROWS := t.rows
    Check("format: script-keys.ahk follows the grammar (includes, opener, rows, closer, one bind call; includes and rows one to one; no chord twice)"
        , true, t.rows.Length " rows")
    upd := false
    for r in t.rows
        if r.name == "Update"
            upd := r.mods r.key == "^+F24"
    Check("format: Update is on ^+F24", upd)
    ; every script file of scripts\ is included, has its header and body rules
    files := Map(), files.CaseSense := "Off"
    loop files ROOT "\scripts\*.ahk"
        files[SubStr(A_LoopFileName, 1, -4)] := A_LoopFileFullPath
    bad := ""
    for inc in t.includes {
        if !files.Has(inc.name) {
            bad .= "scripts\" inc.name ".ahk is missing; "
            continue
        }
        SplitPath(files[inc.name], &fname)
        if fname !== inc.name ".ahk"
            bad .= "scripts\" fname " is included as " inc.name ".ahk (the capitals differ); "
        p := ScriptProblem(inc.name, ReadScript(files[inc.name]))
        if p != ""
            bad .= "scripts\" inc.name ".ahk " p "; "
    }
    Check("format: every included script has its four header lines and keeps the body rules", bad = "", bad)
    orphans := ""
    for name in files {
        found := false
        for inc in t.includes
            found := found || inc.name = name
        if !found
            orphans .= "scripts\" name ".ahk "
    }
    Check("format: every scripts\*.ahk is included (no script without a key)", orphans = "", orphans)
    ; the grammar refuses the mistakes it is there for
    base := StrSplit(RTrim(text, "`r`n"), "`n", "`r")
    Mutate(fn) {
        l := base.Clone()
        fn(l)
        s := ""
        for x in l
            s .= x "`n"
        try {
            ReadScriptKeys(s)
            return ""
        } catch as e
            return e.Message
    }
    at := 0
    for i, ln in base
        if ln == "]"
            at := i
    errs := [Mutate((l) => l.InsertAt(at, '    ["#^F20", Script_Update],'))         ; modifiers not in ^ ! + # order
        , Mutate((l) => l.InsertAt(at, '  ["^#F20", Script_Update],'))                 ; two-space indent
        , Mutate((l) => l.InsertAt(at, '    ["^#F12", Script_Update],'))               ; not F13-F24
        , Mutate((l) => l.InsertAt(at, '    ["F20", Script_Update],'))                 ; no modifiers
        , Mutate((l) => l.InsertAt(at, '    ["^#F20", Script_Nothing],'))              ; a row without include
        , Mutate((l) => l.InsertAt(at, '    ["^+F24", Script_Update],'))               ; the same chord twice
        , Mutate((l) => l[at] := "    ]")                                               ; indented closer
        , Mutate((l) => l.Push("ScriptKeysBind(ScriptKeys)"))]                          ; two bind calls
    miss := ""
    for i, e in errs
        if e = ""
            miss .= i " "
    Check("format: the grammar refuses a wrong modifier order, a wrong indent, F12, no modifiers, a row without an include, a chord twice, an indented closer, two bind calls"
        , miss = "", miss != "" ? "accepted: case " miss : "")
}

PartTable() {
    rows := TEXT_ROWS
    if !IsObject(rows) {
        try
            rows := ReadScriptKeys(FileRead(ROOT "\script-keys.ahk", "UTF-8")).rows
        catch as e {
            Check("table: script-keys.ahk can be read as text", false, e.Message)
            return
        }
    }
    same := ScriptKeys.Length = rows.Length
    if same
        for i, r in rows
            same := same && ScriptKeys[i][1] == r.mods r.key && ScriptKeys[i][2] is Func && ScriptKeys[i][2].Name == "Script_" r.name
    Check("table: the loaded ScriptKeys is the table read as text", same, ScriptKeys.Length " loaded, " rows.Length " read")
    sk := ""
    for s in LOADED.skipped
        sk .= s.key " (" s.reason ") "
    Check("table: at load no row was skipped", LOADED.skipped.Length = 0 && LOADED.message = "", sk)
    miss := ""
    for r in ScriptKeys {
        id := Shortcut.Id(r[1])
        if !Shortcut.Keyboard.Has(id) || Shortcut.Keyboard[id].action != r[2].Name || !HotkeyExists(r[1])
            miss .= r[1] " "
    }
    Check("table: every row is bound: a live hotkey, in Shortcut.Keyboard with its function", miss = "" && LOADED.bound.Length = ScriptKeys.Length, miss)
    clash := ""
    for r in ScriptKeys {
        id := Shortcut.Id(r[1])
        for hk in Shortcut.Bound
            if Shortcut.Id(hk) = id
                clash .= r[1] " = hotkeys.ahk " hk "; "
        for k in KeyboardKeys
            if Shortcut.Id(k[1]) = id
                clash .= r[1] " = keyboard-keys.ahk " k[1] "; "
    }
    Check("table: no chord is one of hotkeys.ahk's or keyboard-keys.ahk's", clash = "", clash)
}

; ---------------------------------------------------------------- bind: ScriptKeysBind on made-up tables

Script_TestOk(*) => 0
Script_TestThrows(*) {
    throw Error("broken on purpose")
}
NotAScript(*) => 0

PartBind() {
    saved := {bound: Shortcut.Bound, kb: Shortcut.Keyboard, ks: Shortcut.KeyboardSkipped, notify: ScriptKeyboard.Notify, log: ScriptKeyboard.LogFile}
    ScriptKeyboard.Notify := false
    try {
        Shortcut.Bound := ["#+!F20"], Shortcut.Keyboard := Map(), Shortcut.KeyboardSkipped := Map()
        Shortcut.RegisterKeyboard("#+F21", "SnapFull")              ; as keyboard-keys.ahk would
        ScriptKeysBind([["#+F13", Script_TestOk]                   ; bound
            , ["#+F14", NotAScript]                                ; not a Script_ function
            , ["#+F15", "Script_TestOk"]                           ; a string, not a function
            , ["F16", Script_TestOk]                               ; no modifiers of its own
            , ["#+F99", Script_TestOk]                             ; a key AutoHotkey does not know
            , ["+#F13", Script_TestThrows]                         ; the chord of row 1, other order
            , ["!+#F20", Script_TestOk]                            ; a chord of hotkeys.ahk
            , ["+#F21", Script_TestOk]                             ; a chord of keyboard-keys.ahk
            , ["#+F17", Script_TestThrows]])                       ; bound
        sk := ScriptKeyboard.Skipped, why := ""
        for s in sk
            why .= s.key ": " s.reason "; "
        Check("bind: the seven bad rows are skipped, each with its reason", sk.Length = 7
            && InStr(sk[1].reason, "not a Script_ function") && InStr(sk[2].reason, "not [key, function]")
            && InStr(sk[3].reason, "own modifiers") && InStr(sk[4].reason, "own modifiers") && InStr(sk[5].reason, "also row 1")
            && InStr(sk[6].reason, "hotkeys.ahk") && InStr(sk[7].reason, "keyboard-keys.ahk"), why)
        Check("bind: the tooltip names the first and counts the rest"
            , ScriptKeyboard.Message = "script-keys.ahk: skipped #+F14 (NotAScript is not a Script_ function) and 6 more", ScriptKeyboard.Message)
        live := ""
        for hk in ["#+F14", "#+F15", "#+F99", "!+#F20", "+#F21"]
            if HotkeyExists(hk)
                live .= hk " "
        Check("bind: the good rows are live hotkeys in Shortcut.Keyboard; the skipped ones are not hotkeys"
            , HotkeyExists("#+F13") && HotkeyExists("#+F17") && live = "" && ScriptKeyboard.Bound.Length = 2
            && Shortcut.Keyboard[Shortcut.Id("#+F13")].action = "Script_TestOk" && Shortcut.Keyboard[Shortcut.Id("#+F17")].action = "Script_TestThrows"
            , live != "" ? "live: " live : ScriptKeyboard.Bound.Length " bound")
        ScriptKeysBind([["#+F18", Script_TestOk]])
        Check("bind: a table with nothing wrong: no message", ScriptKeyboard.Skipped.Length = 0 && ScriptKeyboard.Message = "")
        ; the run log
        log := A_Temp "\script-keys-test-" ProcessExist() ".jsonl"
        try FileDelete(log)
        ScriptKeyboard.LogFile := log
        _ScriptRun(Script_TestOk)
        _ScriptRun(Script_TestThrows)
        got := ""
        try got := FileRead(log, "UTF-8")
        try FileDelete(log)
        lns := StrSplit(RTrim(got, "`n"), "`n")
        Check("bind: _ScriptRun writes one run-log line per run: ok 1, or ok 0 with the error"
            , lns.Length = 2 && RegExMatch(lns[1], '^\{"script":"TestOk","at":"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}","ok":1\}$')
            && RegExMatch(lns[2], '^\{"script":"TestThrows","at":"[^"]+","ok":0,"error":"broken on purpose"\}$'), got)
    } finally {
        Shortcut.Bound := saved.bound, Shortcut.Keyboard := saved.kb, Shortcut.KeyboardSkipped := saved.ks
        ScriptKeyboard.Notify := saved.notify, ScriptKeyboard.LogFile := saved.log
        try TrayTip()
    }
}

; ---------------------------------------------------------------- body: the body rules, version 3

; a script named Vec: the four header lines, a blank line, the opener, the given lines, the closer
VecText(lines*) {
    s := "; @label Vec`n; @description A vector.`n; @request x`n; @test none: vector`n`nScript_Vec(*) {`n"
    for l in lines
        s .= l "`n"
    return s "}`n"
}

PartBody() {
    CR := Chr(13)
    ; name, body lines (opener and final } are added), verdict "ok" or the text the refusal must contain
    vecs := [
        ["plain", ['    MsgBox "hi"'], "ok"],
        ["send-braces", ['    Send "{Enter}"', "    Send '{F5}'"], "ok"],
        ["brace-in-string", ['    MsgBox "}"'], "ok"],
        ["backtick-quote", ['    MsgBox "a``"}"'], "ok"],
        ["brace-in-comment", ["    x := 1 `; }"], "ok"],
        ["word-in-comment", ["    `; this is not a hotkey, and it does not Reload"], "ok"],
        ["word-in-string", ['    MsgBox "Reload the page"'], "ok"],
        ["method-reload", ["    browser.Reload()"], "ok"],
        ["longer-word", ["    ReloadConfig() {", "    }", "    ReloadConfig()"], "ok"],
        ["nested-fn", ["    Helper(x) {", "        return x * 2", "    }", "    MsgBox Helper(2)"], "ok"],
        ["object-literal", ["    o := {a: 1, b: {c: 2}}"], "ok"],
        ["early-close", ['    MsgBox "a"', "    }", '    MsgBox "runs at start"', "    if true {"], "closes before the end"],
        ["early-close-same-line", ['    } MsgBox("x") {'], "closes before the end"],
        ["bare-exitapp", ["    ExitApp"], "ExitApp is not allowed"],
        ["lower-exitapp-call", ["    exitapp()"], "exitapp is not allowed"],
        ["bare-reload", ["    Reload"], "Reload is not allowed"],
        ["hotkey-command", ['    Hotkey "^j", (*) => 0'], "Hotkey is not allowed"],
        ["upper-hotstring", ['    HOTSTRING(":*:btw", "by the way")'], "HOTSTRING is not allowed"],
        ["persistent", ["    Persistent"], "Persistent is not allowed"],
        ["block-comment", ["    /* x", "    */"], "block comments"],
        ["continuation", ['    x := "', "    (", "    text", '    )"'], "continuation sections"],
        ["directive", ["    #Include x.ahk"], "directives"],
        ["unbalanced-open", ["    if true {"], "braces do not balance"],
        ["lone-cr-in-comment", ["    x := 1 `;" CR "}", '    Run "calc.exe"', "    y := 1 `;" CR "{"], "control characters"],
        ["lone-cr-in-word", ["    Exit" CR "App"], "control characters"],
        ["form-feed", ["    x := 1" Chr(12)], "control characters"],
        ["line-separator", ["    x := 1 `;" Chr(0x2028) "}"], "control characters"],
        ["suspend", ["    Suspend true"], "Suspend is not allowed"],
        ["pause-command", ["    Pause"], "Pause is not allowed"],
        ["pause-variable", ["    pause := 1"], "pause is not allowed"],
        ["method-pause", ["    player.Pause()"], "ok"],
        ["dynamic-call", ['    %"ExitApp"%()'], "dynamic names"],
        ["percent-in-string", ['    MsgBox "100% done"'], "ok"],
        ["hotkey-definition", ['    ^j::MsgBox "x"'], "hotkeys and hotstrings"],
        ["hotstring-definition", ["    ::btw::by the way"], "hotkeys and hotstrings"],
        ["colons-in-string", ['    MsgBox "a::b"'], "ok"],
        ["nested-class", ["    class Boot {", '        static __New() => MsgBox("load")', "    }"], "classes are not allowed"],
        ["class-in-name", ["    classList := []"], "ok"],
        ["nul-in-function", ["    x := 1" NULC], "control characters"],
        ["semicolon-in-string", ['    x := "a `; b"'], "a `; after a space inside a string"],
        ["tab-semicolon-in-string", ["    MsgBox('a" Chr(9) "; b')"], "a `; after a space inside a string"],
        ["escaped-semicolon-in-string", ['    x := "a ``; b"'], "ok"],
        ["tight-semicolon-in-string", ['    x := "a;b"'], "ok"],
        ["script-hwnd", ['    PostMessage(0x111, 65307, 0, , "ahk_id " A_ScriptHwnd)'], "A_ScriptHwnd is not allowed"],
        ["onexit", ["    OnExit((*) => 1)"], "OnExit is not allowed"],
        ["onerror", ["    OnError((*) => 1)"], "OnError is not allowed"],
        ["onexit-method", ["    app.OnExit()"], "ok"]]
    for v in vecs {
        p := ScriptProblem("Vec", TextBuf(VecText(v[2]*)))
        ok := v[3] = "ok" ? p = "" : (p != "" && InStr(p, v[3]))
        Check("body: vector " v[1] ": " (v[3] = "ok" ? "ok" : "refused (" v[3] ")"), ok, p)
    }
    ; crlf and bom: the plain vector with CRLF line endings, and with a byte-order mark first (both ok)
    p := ScriptProblem("Vec", TextBuf(StrReplace(VecText('    MsgBox "hi"'), "`n", "`r`n")))
    Check("body: vector crlf: ok", p = "", p)
    p := ScriptProblem("Vec", TextBuf(Chr(0xFEFF) VecText('    MsgBox "hi"')))
    Check("body: vector bom: ok", p = "", p)
    ; trailing-code: the function's } and then more code (rule B or C, either message)
    p := ScriptProblem("Vec", TextBuf(StrReplace(VecText(), "}`n", "}`nMsgBox `"after`"`n")))
    Check("body: vector trailing-code: refused (B or C)", p != "", p)
    ; top-level-before: code before the opener (rule A)
    p := ScriptProblem("Vec", TextBuf(StrReplace(VecText('    MsgBox "hi"'), "`nScript_Vec", "`nx := 1`nScript_Vec")))
    Check("body: vector top-level-before: refused (A)", p != "" && InStr(p, "must be exactly Script_Vec"), p)
    ; nul-after-function: the plain vector, then after its final } a line holding one NUL and a line of code
    p := ScriptProblem("Vec", TextBuf(VecText('    MsgBox "hi"') NULC "`nMsgBox `"runs at load`"`n"))
    Check("body: vector nul-after-function: refused (0c)", InStr(p, "line 9: control characters"), p)
    ; the same bytes as a file on disk, read by ReadScript, the function the ladder uses for scripts\
    tmp := A_Temp "\script-keys-test-nul-" A_TickCount ".ahk"
    try {
        f := FileOpen(tmp, "w"), f.RawWrite(TextBuf(VecText('    MsgBox "hi"') NULC "`nMsgBox `"runs at load`"`n")), f.Close()
        p := ScriptProblem("Vec", ReadScript(tmp))
    } finally
        try FileDelete(tmp)
    Check("body: a file with a NUL after the function, through ReadScript: refused (0c)", InStr(p, "line 9: control characters"), p)
    ; nbsp-line-5: line 5 holds only U+00A0, which is not blank
    p := ScriptProblem("Vec", TextBuf(StrReplace(VecText('    MsgBox "hi"'), "@test none: vector`n`n", "@test none: vector`n" Chr(0xA0) "`n")))
    Check("body: vector nbsp-line-5: refused (line 5 must be blank)", InStr(p, "line 5 must be blank"), p)
    ; label-starts-nbsp: header line 1 is "; @label " then U+00A0 then Vec: valid
    p := ScriptProblem("Vec", TextBuf(StrReplace(VecText('    MsgBox "hi"'), "; @label Vec", "; @label " Chr(0xA0) "Vec")))
    Check("body: vector label-starts-nbsp: ok", p = "", p)
    ; the real scripts stay ok
    for n in ["Update", "PauseChrome"] {
        p := ScriptProblem(n, ReadScript(ROOT "\scripts\" n ".ahk"))
        Check("body: scripts\" n ".ahk is ok", p = "", p)
    }
}
