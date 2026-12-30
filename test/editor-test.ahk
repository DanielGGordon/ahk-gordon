#Requires AutoHotkey v2.0
#SingleInstance Off
; editor-test.ahk -- the shortcut editor's reader, writer and findings in process, no window
; (docs/shortcut-editor-design.md section 11, E1 to E8 in part). Expected bytes are written out here, or made
; with this script's own search-and-replace on the shipped hotkeys.ahk; never with the editor's writer.
;
;   test/vm.sh run editor-test.ahk all
;   test/vm.sh run editor-test.ahk write,shapes,findings,shortcut
;
; keyboard-keys.ahk is included as main.ahk includes it (its 35 keys bound at load, in Shortcut.Keyboard).
;
;   read      E1  the shipped file: 44 rows, every one editable, every key its default, no finding
;   write     E2 E3 E4  unchanged model -> the same text (LF, CRLF, mixed, byte order mark, no final newline);
;             one change -> one line, aligned as section 4.8 says, and back again -> the input; 44 changes at
;             once read back as pending
;   shapes    E5  hand-edited shapes: the read-only scope and reason; a write leaves read-only lines alone
;   findings  E7  every row of the Windows table found; none for the shipped keys; F1 F2 F3 F4 F6 F7 F8;
;             F9 for a chord of keyboard-keys.ahk, with its action's name, bound or skipped at start (a chord
;             hotkeys.ahk already had)
;   shortcut  E8  Parse / Hotkey / Key / Text / Id over a table; Text gives today's hints for the defaults
;   files     a real file with a byte order mark read whole; the backup of a read-only file, twice; the
;             put-back done, missing and blocked; the file losing a row while open keeps the current row by id
;   crosscheck  the start check that AutoHotkey bound what the editor reads: with hotkeys.ahk's shortcuts
;             registered as its bind functions register them and keyboard-keys.ahk bound, 0 differences;
;             a keyboard key that were registered like hotkeys.ahk's would be 1 difference (the control)
#Include lib\winprobe.ahk
#Include ..\lib\snap.ahk
#Include ..\lib\snap-split.ahk
#Include ..\scripts\shortcuts\shortcut-editor.ahk
#Include ..\scripts\shortcuts\snap-keyboard.ahk
#Include ..\keyboard-keys.ahk

FAILS := 0, CHECKS := 0
SHIPPED := FileRead(A_ScriptDir "\..\hotkeys.ahk", "UTF-8-RAW")
parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["read", "write", "shapes", "findings", "shortcut", "files", "crosscheck"]
for part in parts {
    try {
        switch part {
            case "read":     PartRead()
            case "write":    PartWrite()
            case "shapes":   PartShapes()
            case "findings": PartFindings()
            case "shortcut": PartShortcut()
            case "files":    PartFiles()
            case "crosscheck": PartCrossCheck()
            default:         Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " " e.Extra " line " e.Line, false)
}
Out({summary: "editor-test", checks: CHECKS, fails: FAILS, pass: FAILS = 0})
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

Row(m, id) {
    for r in m.rows
        if r.id = id
            return r
    throw Error("no row " id)
}

Sub(text, old, new) {
    if !InStr(text, old, true)
        throw Error("not found: " old)
    return StrReplace(text, old, new, true, , 1)
}

; one change through the writer: returns the new text
Change(text, id, key) {
    m := ShortcutEditor.Read(text)
    Row(m, id).key := key
    return ShortcutEditor.Write(m)
}

LineWith(text, start) {
    for L in StrSplit(text, "`n", "`r")
        if InStr(L, start, true) = 1
            return L
    return ""
}

DiffCount(a, b) {
    la := StrSplit(a, "`n"), lb := StrSplit(b, "`n"), n := 0
    if la.Length != lb.Length
        return -1
    for i, x in la
        n += !(x == lb[i])
    return n
}

PartRead() {
    m := ShortcutEditor.Read(SHIPPED)
    bad := ""
    for r in m.rows
        if !r.editable || !r.hasDefault || !(r.fileKey == r.default)
            bad .= r.id " "
    Check("read: 44 rows, editable, every key its default", m.rows.Length = 44 && bad = "" && !m.readOnly, {rows: m.rows.Length, bad: bad})
    seen := Map()
    for r in m.rows
        seen[r.id] := 1
    miss := ""
    for id in ShortcutEditor.Defaults
        if !seen.Has(id)
            miss .= id " "
    Check("read: the defaults table has no id the file lacks", miss = "", {missing: miss})
    n := 0
    for i, f in ShortcutEditor.Findings(m)
        n += f.Length
    Check("read: no finding for the shipped file, keyboard-keys.ahk's 35 keys loaded", n = 0 && Shortcut.Keyboard.Count = 35
        , {findings: n, keyboardKeys: Shortcut.Keyboard.Count})
}

PartWrite() {
    base := SHIPPED
    for name, t in Map("LF", base, "CRLF", StrReplace(base, "`n", "`r`n"), "mixed", RegExReplace(base, "(SnapKeys := \[)`n", "$1`r`n")
        , "BOM", Chr(0xFEFF) base, "no final newline", RTrim(base, "`n")) {
        m := ShortcutEditor.Read(t)
        Check("write: unchanged model gives the input, " name, ShortcutEditor.Write(m) == t && m.rows.Length = 44)
    }
    ; section 4.8's table: the action stays in its column; a long key leaves one space; back = the input
    cases := [["PgUp", '    ["PgUp",    SnapLeftHalf],'], ["q", '    ["q",       SnapLeftHalf],'], ["^!q", '    ["^!q",     SnapLeftHalf],']
        , ["NumpadEnter", '    ["NumpadEnter", SnapLeftHalf],'], ["vkC0", '    ["vkC0",    SnapLeftHalf],'], ["$F13", '    ["$F13",    SnapLeftHalf],']]
    for c in cases {
        out := Change(base, "SnapKeys/SnapLeftHalf", c[1])
        want := Sub(base, '    ["Left",    SnapLeftHalf],', c[2])
        Check("write: Left half -> " c[1], out == want && DiffCount(base, out) = 1, {diff: DiffCount(want, out)})
        back := Change(out, "SnapKeys/SnapLeftHalf", "Left")
        Check("write: and back to Left gives the input", back == base)
    }
    ; a single line with a comment, a save row, a row with a comment: one line, the comment's ; in its column
    for c in [["modifier", "^!", 'SnapModifier := "^#!"', 'SnapModifier := "^!"'], ["picker", "^!p", 'SnapPickerKey := "Space"', 'SnapPickerKey := "^!p"']
        , ["clipboard", "^!v", 'ClipboardHistoryKey := "#v"', 'ClipboardHistoryKey := "^!v"']
        , ["SnapSaveKeys/save/2", "F8", '    ["F6",      "save",     2],', '    ["F8",      "save",     2],']
        , ["SnapKeys/SnapBottomCenterSixth", "x", '    [",",       SnapBottomCenterSixth],', '    ["x",       SnapBottomCenterSixth],']
        , ["SnapSplitKeys/SnapSplitTopBottom", "Numpad1", '    ["1",       SnapSplitTopBottom],', '    ["Numpad1", SnapSplitTopBottom],']] {
        out := Change(base, c[1], c[2])
        oldLine := LineWith(base, c[3]), newLine := LineWith(out, c[4])
        ok := newLine != "" && DiffCount(base, out) = 1 && InStr(oldLine, Chr(59)) = InStr(newLine, Chr(59))
        Check("write: " c[1] " -> " c[2] ", one line, the comment in its column", ok, {old: oldLine, new: newLine})
    }
    ; CRLF: one change keeps every line ending
    crlf := StrReplace(base, "`n", "`r`n")
    out := Change(crlf, "SnapKeys/SnapLeftHalf", "q")
    Check("write: CRLF kept on the changed line and the others", out == StrReplace(Sub(base, '["Left",    SnapLeftHalf]', '["q",       SnapLeftHalf]'), "`n", "`r`n"))
    ; E4: every row changed at once
    m := ShortcutEditor.Read(base), k := 0
    m.rows[1].key := "^!"
    for r in m.rows
        if r.kind = "key"
            r.key := "vk" Format("{:02X}", 0x30 + Mod(k++, 40))
    out := ShortcutEditor.Write(m)
    m2 := ShortcutEditor.Read(out), bad := ""
    for i, r in m.rows
        if !(m2.rows[i].fileKey == r.key)
            bad .= r.id " "
    Check("write: 44 changes at once read back as pending, 44 lines differ", bad = "" && DiffCount(base, out) = 44, {bad: bad, lines: DiffCount(base, out)})
}

PartShapes() {
    base := SHIPPED
    S(name, text, fn) {
        m := ShortcutEditor.Read(text)
        try
            ok := fn(m)
        catch as e
            ok := false
        Check("shapes: " name, ok, {why: m.why})
        return m
    }
    RO(m, id) => !Row(m, id).editable
    S("a row over two lines: read-only in its place", Sub(base, '    ["Right",   SnapRightHalf],', '    ["Right",`n        SnapRightHalf],')
        , (m) => m.rows[3].kind = "line" && !m.rows[3].editable && RegExMatch(m.rows[3].why, "^line \d+ is written") && !m.readOnly && Row(m, "SnapKeys/SnapLeftHalf").editable)
    S("two rows on one line", Sub(base, '    ["Right",   SnapRightHalf],', '    ["Right",   SnapRightHalf], ["Up", SnapTopHalf],')
        , (m) => m.rows[3].kind = "line" && !m.readOnly)
    S("SnapKeys.Push after the table: the table read-only", Sub(base, "SnapBindHotkeys(SnapModifier, SnapKeys)", 'SnapKeys.Push(["x", SnapFull])`nSnapBindHotkeys(SnapModifier, SnapKeys)')
        , (m) => RO(m, "SnapKeys/SnapLeftHalf") && InStr(Row(m, "SnapKeys/SnapLeftHalf").why, "SnapKeys is also changed on line") && Row(m, "SnapSplitKeys/SnapSplitTopBottom").editable)
    S("a bind with ^! in place of SnapModifier", Sub(base, "SnapSplitBind(SnapModifier, SnapSplitKeys)", 'SnapSplitBind("^!", SnapSplitKeys)')
        , (m) => RO(m, "SnapSplitKeys/SnapSplitTopBottom") && InStr(Row(m, "SnapSplitKeys/SnapSplitTopBottom").why, "is not bound with SnapModifier (line"))
    S("a missing bind", Sub(base, "SnapSaveBind(SnapModifier, SnapSaveKeys)", "")
        , (m) => RO(m, "SnapSaveKeys/save/1") && Row(m, "SnapSaveKeys/save/1").why = "SnapSaveKeys is not bound with SnapModifier")
    S('SnapModifier := "<^>!": the whole list read-only', Sub(base, 'SnapModifier := "^#!"', 'SnapModifier := "<^>!"')
        , (m) => m.readOnly && InStr(m.why, "SnapModifier is written in a form the editor does not know"))
    S("SnapModifier twice", Sub(base, "SnapKeys := [", 'SnapModifier := "^!"`nSnapKeys := [')
        , (m) => m.readOnly && InStr(m.why, "SnapModifier is assigned twice"))
    for k in ["<^q", "~Left"]
        S('key "' k '": that row read-only', Sub(base, '["Left",    SnapLeftHalf]', '["' k '",    SnapLeftHalf]')
            , ((k, m) => RO(m, "SnapKeys/SnapLeftHalf") && Row(m, "SnapKeys/SnapLeftHalf").why = '"' k '" is written in a form the editor does not change').Bind(k))
    m := S("an unknown key: editable, blocked", Sub(base, '["Left",    SnapLeftHalf]', '["Lefft",   SnapLeftHalf]')
        , (m) => Row(m, "SnapKeys/SnapLeftHalf").editable)
    f := ShortcutEditor.Findings(m)
    Check("shapes: the unknown key's finding", f[2].Length && f[2][1].id = "F4" && f[2][1].text = 'AutoHotkey does not know the key "Lefft"')
    ; a tab after a key: left alone by the alignment
    t := Sub(base, '    ["Left",    SnapLeftHalf],', '    ["Left",`tSnapLeftHalf],')
    out := Change(t, "SnapKeys/SnapLeftHalf", "q")
    Check("shapes: a tab after the key is kept", InStr(out, '    ["q",`tSnapLeftHalf],', true) && DiffCount(t, out) = 1)
    ; a write with a read-only row leaves its line alone
    t := Sub(base, '    ["Right",   SnapRightHalf],', '    [MyKey,     SnapRightHalf],')
    out := Change(t, "SnapKeys/SnapLeftHalf", "q")
    Check("shapes: a write leaves the read-only line untouched", out == Sub(t, '["Left",    SnapLeftHalf]', '["q",       SnapLeftHalf]'))
    ; the whole list read-only: Write refuses
    m := ShortcutEditor.Read(Sub(base, 'SnapModifier := "^#!"', 'SnapModifier := "<^>!"'))
    refused := false
    try ShortcutEditor.Write(m)
    catch
        refused := true
    Check("shapes: Write refuses a read-only list", refused)
}

PartFindings() {
    m := ShortcutEditor.Read(SHIPPED)
    r := Row(m, "SnapKeys/SnapLeftHalf"), ri := 0
    for i, x in m.rows
        if x = r
            ri := i
    Kinds(key) {
        r.key := key
        s := ""
        for x in ShortcutEditor.Findings(m)[ri]
            s .= x.id " "
        r.key := "Left"
        return Trim(s)
    }
    miss := ""
    for w in ShortcutEditor.WindowsKeys {
        hk := StrReplace(w[1], "digit", "7")
        mods := Shortcut.Split(hk).mods
        key := Shortcut.ForChord(mods, Shortcut.Split(hk).key, "^#!")
        if !InStr(Kinds(key), "F5")
            miss .= w[1] " "
    }
    Check("findings: F5 for every row of Windows' table", miss = "", {missing: miss})
    Check("findings: F1 for another row's chord", Kinds("Right") = "F1")
    Check("findings: F1 between a plain key and an own chord that are the same", Kinds("^#!Right") = "F1")
    Check("findings: F2 for Win+L", InStr(Kinds("#l"), "F2"))
    Check("findings: F3 for Ctrl+Alt+Delete, with and without Shift", Kinds("^!Delete") = "F3" && InStr(Kinds("^!+Delete"), "F3"))
    Check("findings: F6 for the four modifiers", InStr(Kinds("^#!+q"), "F6"))
    Check("findings: F7 for F13 alone, d alone, Shift+a", Kinds("$F13") = "F7" && Kinds("$d") = "F7" && Kinds("+a") = "F7")
    Check("findings: F8 for Ctrl+c and Alt+x, not Ctrl+Alt+x", Kinds("^c") = "F8" && Kinds("!x") = "F8" && Kinds("^!x") = "")
    ; F9: a chord keyboard-keys.ahk binds (Shortcut.Keyboard), in any modifier order; not one it does not bind
    Check("findings: F9 for a keyboard key (Ctrl+Alt+Shift+F13, Ctrl+Shift+F17), not for Ctrl+Win+Alt+F13 or Ctrl+Alt+F13"
        , Kinds("^!+F13") = "F9" && Kinds("+^!F13") = "F9" && Kinds("^+F17") = "F8 F9" && Kinds("^#!F13") = "" && Kinds("^!F13") = ""
        , {meh: Kinds("^!+F13"), ctrlShift: Kinds("^+F17")})
    r.key := "^!+F13"
    t := ""
    for x in ShortcutEditor.Findings(m)[ri]
        if x.id = "F9"
            t := x.text
    r.key := "Left"
    Check("findings: F9's text names the chord and the keyboard key's action"
        , t == "Ctrl+Alt+Shift+F13 is a keyboard key in keyboard-keys.ahk (Top Left Quarter). hotkeys.ahk would take it and that keyboard key would stop working."
        , {text: t})
    ; F9 after the restart: hotkeys.ahk now has Ctrl+Alt+Shift+F13 (written +^!F13), so the binder skipped that
    ; row of keyboard-keys.ahk and it is not in Shortcut.Keyboard. The warning must stay, for the row that has
    ; the chord and for any row given it later.
    savedBound := Shortcut.Bound, savedKb := Shortcut.Keyboard, savedSkip := Shortcut.KeyboardSkipped, savedNotify := Snap.Notify
    try {
        Snap.Notify := "off"
        Shortcut.Bound := ["+^!F13"], Shortcut.Keyboard := Map(), Shortcut.KeyboardSkipped := Map()
        KeyboardKeysBind(KeyboardKeys)
        r.key := "^!+F13"
        t := ""
        for x in ShortcutEditor.Findings(m)[ri]
            if x.id = "F9"
                t := x.text
        r.key := "Left"
        Check("findings: F9 also for a keyboard row skipped at start (hotkeys.ahk took its chord), in any modifier order"
            , !Shortcut.Keyboard.Has(Shortcut.Id("^!+F13")) && Shortcut.KeyboardSkipped.Has(Shortcut.Id("^!+F13")) && Shortcut.Keyboard.Count = 34
            && Kinds("^!+F13") = "F9" && Kinds("!^+F13") = "F9" && Kinds("^+F17") = "F8 F9" && Kinds("^#!F13") = ""
            , {keyboard: Shortcut.Keyboard.Count, skipped: Shortcut.KeyboardSkipped.Count, meh: Kinds("^!+F13")})
        Check("findings: F9's text for a skipped keyboard row says the keyboard key does nothing"
            , t == "Ctrl+Alt+Shift+F13 is a keyboard key in keyboard-keys.ahk (Top Left Quarter). hotkeys.ahk has taken it, so that keyboard key does nothing."
            , {text: t})
    } finally
        Shortcut.Bound := savedBound, Shortcut.Keyboard := savedKb, Shortcut.KeyboardSkipped := savedSkip, Snap.Notify := savedNotify
    ; F9 for a script key (script-keys.ahk registers Script_<Name> rows the same way): names script-keys.ahk and the
    ; script, not keyboard-keys.ahk and "Script_ Update"
    savedKb := Shortcut.Keyboard, savedSkip := Shortcut.KeyboardSkipped
    try {
        Shortcut.Keyboard := Map(), Shortcut.KeyboardSkipped := Map()
        Shortcut.RegisterKeyboard("^!+F20", "Script_Update")
        r.key := "^!+F20"
        t := ""
        for x in ShortcutEditor.Findings(m)[ri]
            if x.id = "F9"
                t := x.text
        Shortcut.Keyboard := Map(), Shortcut.KeyboardSkipped := Map(Shortcut.Id("^!+F20"), {action: "Script_Update"})
        t2 := ""
        for x in ShortcutEditor.Findings(m)[ri]
            if x.id = "F9"
                t2 := x.text
        r.key := "Left"
        Check("findings: F9's text for a script key names script-keys.ahk and the script (bound, and skipped at start)"
            , t == "Ctrl+Alt+Shift+F20 is a script key in script-keys.ahk (Update). hotkeys.ahk would take it and that script key would stop working."
            && t2 == "Ctrl+Alt+Shift+F20 is a script key in script-keys.ahk (Update). hotkeys.ahk has taken it, so that script key does nothing."
            , {bound: t, skipped: t2})
    } finally
        Shortcut.Keyboard := savedKb, Shortcut.KeyboardSkipped := savedSkip
    ; the shared modifier set to Win: the plain rows whose key Windows owns
    Row(m, "modifier").key := "#"
    n := 0, want := 0
    for i, f in ShortcutEditor.Findings(m) {
        x := m.rows[i]
        for y in f
            n += y.id = "F5"
        if x.kind = "key" && RegExMatch(x.key, "^(Left|Right|Up|Down|[a-z]|\d|,|\.|Enter|Space|F\d+)$")
            for w in ShortcutEditor.WindowsKeys
                if Shortcut.Id(StrReplace(w[1], "digit", x.key)) = Shortcut.Id("#" x.key) && (w[1] != "#digit" || IsDigit(x.key)) {
                    want++
                    break
                }
    }
    Check("findings: modifier Win flags exactly the rows whose Win+key Windows owns", n = want && n > 0, {flagged: n, want: want})
}

PartShortcut() {
    T := [["Left", 1, 0, "", "Left"], ["^!q", 1, 1, "^!", "q"], ["$F13", 1, 1, "", "F13"], ["+", 1, 0, "", "+"], [",", 1, 0, "", ","]
        , ["<^q", 0, 0, "", ""], ["~Left", 0, 0, "", ""], ["Lefft", 0, 0, "", "Lefft"], ["^^q", 0, 0, "", ""]]
    bad := ""
    for c in T {
        p := Shortcut.Parse(c[1])
        if p.ok != c[2] || p.own != c[3] || (c[2] && (p.mods != c[4] || p.key != c[5]))
            bad .= c[1] " "
    }
    Check("shortcut: Parse over a table", bad = "", {bad: bad})
    Check("shortcut: Hotkey", Shortcut.Hotkey("^#!", "Left") = "^#!Left" && Shortcut.Hotkey("^#!", "^!q") = "^!q" && Shortcut.Hotkey("^#!", "$F13") = "$F13")
    Check("shortcut: Key", Shortcut.Key("^!q") = "q" && Shortcut.Key("Left") = "Left" && Shortcut.Key("$F13") = "F13")
    Check("shortcut: Text", Shortcut.Text("^#!e") = "Ctrl+Win+Alt+E" && Shortcut.Text("^#!F6") = "Ctrl+Win+Alt+F6" && Shortcut.Text("#Escape") = "Win+Esc"
        && Shortcut.Text("^PgDn") = "Ctrl+Page Down" && Shortcut.Text("$Volume_Mute") = "Volume Mute")
    Check("shortcut: Id: order and case do not matter", Shortcut.Id("^#!u") = Shortcut.Id("#^!U") && Shortcut.Id("^#!Enter") != Shortcut.Id("^#!NumpadEnter"))
    ; today's hints: the picker's footer and the save tooltip, written out as they were before Shortcut
    old := ""
    for k, v in ShortcutEditor.Defaults
        if k != "modifier" && Shortcut.Text(Shortcut.Hotkey("^#!", v)) !== (k = "clipboard" ? "Win+V" : "Ctrl+Win+Alt+" (StrLen(v) = 1 ? StrUpper(v) : v))
            old .= k " "
    Check("shortcut: Text gives today's hint for every default", old = "", {bad: old})
}

PartFiles() {
    dir := A_Temp "\ahk-gordon-editor-files-" ProcessExist()
    DirCreate(dir)
    path := dir "\hotkeys.ahk"
    try {
        ; a byte order mark (written by FileOpen's "UTF-8"): every byte read
        f := FileOpen(path, "w", "UTF-8"), f.Write(SHIPPED), f.Close()
        b := ShortcutEditor._ReadBytes(path)
        Check("files: a file with a byte order mark is read whole, the mark included", IsObject(b) && b.Size = FileGetSize(path)
            && NumGet(b, 0, "uchar") = 0xEF && NumGet(b, 1, "uchar") = 0xBB && NumGet(b, 2, "uchar") = 0xBF, {size: IsObject(b) ? b.Size : -1, file: FileGetSize(path)})
        text := ShortcutEditor._Decode(b), m := ShortcutEditor.Read(text), n := 0
        for r in m.rows
            n += r.editable
        Check("files: it decodes and encodes back to the same bytes; 44 rows, every one editable"
            , ShortcutEditor._SameBytes(ShortcutEditor._Encode(text), b) && m.rows.Length = 44 && n = 44, {rows: m.rows.Length, editable: n})
        ; the backup of a read-only hotkeys.ahk, twice
        FileSetAttrib("+R", path)
        ok1 := false, ok2 := false, err := ""
        try {
            ShortcutEditor._Backup(path), ok1 := true
            ShortcutEditor._Backup(path), ok2 := true
        } catch as e
            err := e.Message
        FileSetAttrib("-R", path)
        Check("files: a read-only hotkeys.ahk is backed up twice, the .bak not read-only", ok1 && ok2 && !InStr(FileGetAttrib(path ".bak"), "R")
            , {first: ok1, second: ok2, error: err})
        ; the put-back: done; the backup missing; the file held open by another program
        FileAppend("; changed`n", path, "UTF-8-RAW")
        r1 := ShortcutEditor._PutBack(path)
        Check("files: the put-back copies the backup", r1 = "" && ShortcutEditor._SameBytes(FileRead(path, "RAW"), FileRead(path ".bak", "RAW")), {result: r1})
        h := FileOpen(path, "r -rwd")
        r2 := ShortcutEditor._PutBack(path)
        h.Close()
        Check("files: a put-back that Windows refuses says so, in Windows' words", r2 != "" && !InStr(r2, "Failed"), {result: r2})
        FileDelete(path ".bak")
        r3 := ShortcutEditor._PutBack(path)
        Check("files: a missing backup is said, not claimed put back", r3 = "hotkeys.ahk.bak is missing", {result: r3})
        ; 8.5: the file loses a row while the window is open; the current row (the last) stays the same row
        f := FileOpen(path, "w", "UTF-8-RAW"), f.Write(SHIPPED), f.Close()
        ShortcutEditor.File := path, ShortcutEditor.Snapshot := ""
        ShortcutEditor._Load()
        last := ShortcutEditor.Model.rows.Length
        ShortcutEditor.Cur := "row:" last, ShortcutEditor._lastRow := "row:" last, ShortcutEditor._hover := "row:" last
        f := FileOpen(path, "w", "UTF-8-RAW"), f.Write(Sub(SHIPPED, '    ["Enter",   SnapFull],`n', "")), f.Close()
        ShortcutEditor._Reload8_5()
        rows := ShortcutEditor.Model.rows
        Check("files: the file read again with a row less, the current row is the same row by id", rows.Length = last - 1
            && ShortcutEditor.Cur = "row:" (last - 1) && rows[last - 1].id = "editor" && ShortcutEditor._lastRow = "row:" (last - 1) && ShortcutEditor._hover = ""
            , {rows: rows.Length, cur: ShortcutEditor.Cur, last: ShortcutEditor._lastRow})
    } finally {
        try FileSetAttrib("-R", path)
        try FileSetAttrib("-R", path ".bak")
        try DirDelete(dir, true)
    }
}

PartCrossCheck() {
    m := ShortcutEditor.Read(SHIPPED)
    pm := ShortcutEditor.PendingModifier(m)
    saved := Shortcut.Bound
    try {
        ; what hotkeys.ahk's bind functions register (Shortcut.Register): one hotkey per row
        Shortcut.Bound := []
        for r in m.rows {
            hk := ShortcutEditor.ChordOf(r, pm)
            if hk != ""
                Shortcut.Register(hk)
        }
        d := ShortcutEditor._CrossCheck(m)
        Check("crosscheck: hotkeys.ahk's 43 shortcuts registered (44 rows less the modifier), keyboard-keys.ahk's 35 bound: 0 differences"
            , d.n = 0 && Shortcut.Bound.Length = 43 && Shortcut.Keyboard.Count = 35, {differ: d.n, which: d.which, bound: Shortcut.Bound.Length})
        Shortcut.Register("^!+F13")
        d := ShortcutEditor._CrossCheck(m)
        Check("crosscheck: control: a keyboard key registered like a hotkeys.ahk shortcut is 1 difference", d.n = 1, {differ: d.n, which: d.which})
    } finally
        Shortcut.Bound := saved
}
