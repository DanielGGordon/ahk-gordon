#Requires AutoHotkey v2.0
#SingleInstance Off
; keyboard-test.ahk -- keyboard-keys.ahk and its binder (scripts\shortcuts\snap-keyboard.ahk) in process, no window, no key
; pressed. The expected table is written out here again from the design; the file is read as text with the
; same grammar Keymap Studio uses, never with the binder's code.
;
;   test/vm.sh run keyboard-test.ahk all
;   test/vm.sh run keyboard-test.ahk table,format
;
;   table   the shipped KeyboardKeys: 35 rows, keys and actions exactly as below and in that order; every
;           single-window layout, every multi-window layout and the picker exactly once; all 35 bound at load
;           (nothing in hotkeys.ahk here), recorded in Shortcut.Keyboard and not in Shortcut.Bound
;   format  keyboard-keys.ahk read as text: one table opener, then only rows, comments and blank lines up to
;           the closer, and its rows are the loaded table's; the LayoutRows table of lib\snap.ahk and the
;           SplitRows table of lib\snap-split.ahk read as text line by line (SixWay's continuation line
;           joined): the same names as the loaded tables and the same cells, so the pictures Keymap Studio
;           draws from the text are where the library puts the windows
;   bind    KeyboardKeysBind on made-up tables: a plain key, a key without modifiers, an unknown key, a
;           function that is not a snap, a layout name as a string and the same chord twice each throw and
;           bind nothing; a chord already in Shortcut.Bound (hotkeys.ahk's) is skipped, listed in
;           SnapKeyboard.Skipped and named in the message; every bound row is a live hotkey, in
;           Shortcut.Keyboard with its action's name and never in Shortcut.Bound
#Include lib\winprobe.ahk
#Include ..\scripts\shortcuts\snap-keyboard.ahk
#Include ..\keyboard-keys.ahk

FAILS := 0, CHECKS := 0
LOADED := {bound: Shortcut.Bound.Length, keyboard: Shortcut.Keyboard.Count, skipped: SnapKeyboard.Skipped.Length}

; key, action: section 2 of the design (Ctrl+Shift+Alt, Ctrl+Shift, Shift+Alt; F13-F21 a 3 x 3 block)
EXPECT := [
    ["^!+F13", "SnapTopLeftQuarter"], ["^!+F14", "SnapTopHalf"], ["^!+F15", "SnapTopRightQuarter"],
    ["^!+F16", "SnapLeftHalf"], ["^!+F17", "SnapFull"], ["^!+F18", "SnapRightHalf"],
    ["^!+F19", "SnapBottomLeftQuarter"], ["^!+F20", "SnapBottomHalf"], ["^!+F21", "SnapBottomRightQuarter"],
    ["^!+F22", "SnapSplitTopBottom"], ["^!+F23", "SnapSplitLeftRight"], ["^!+F24", "SnapSplitFourWay"],
    ["^+F13", "SnapTopLeftSixth"], ["^+F14", "SnapTopCenterSixth"], ["^+F15", "SnapTopRightSixth"],
    ["^+F16", "SnapLeftThird"], ["^+F17", "SnapCenterThird"], ["^+F18", "SnapRightThird"],
    ["^+F19", "SnapBottomLeftSixth"], ["^+F20", "SnapBottomCenterSixth"], ["^+F21", "SnapBottomRightSixth"],
    ["^+F22", "SnapSplitThreeColumns"], ["^+F23", "SnapSplitSixWay"],
    ["!+F13", "SnapTopTwoThirds"], ["!+F14", "SnapTopThird"], ["!+F15", "SnapRightTwoThirds"],
    ["!+F16", "SnapLeftFourth"], ["!+F17", "SnapCenterHalf"], ["!+F18", "SnapRightFourth"],
    ["!+F19", "SnapLeftTwoThirds"], ["!+F20", "SnapBottomThird"], ["!+F21", "SnapBottomTwoThirds"],
    ["!+F22", "SnapMiddleThird"], ["!+F23", "SnapSplitWideCenter"], ["!+F24", "SnapOpenPicker"]]

; The grammar of keyboard-keys.ahk, copied exactly from the design (section 1), as Keymap Studio reads it.
; Its table closer is "]" in column 0: an indented "]" there is not a closer but a line that is not a row,
; an error. The library tables (LayoutRows, SplitRows) close with "]" indented or not.
CLOSER_KEYS := "^\]\s*(;.*)?$"
CLOSER_LIB := "^\s*\]\s*(;.*)?$"
KEYS_OPENER := "^KeyboardKeys\s*:=\s*\[\s*(;.*)?$"
KEYS_ROW := '^\s*\["([\^!+#]{1,4})([A-Za-z0-9]+)",\s*([A-Za-z_][A-Za-z0-9_]*)\s*\],?\s*(;.*)?$'

parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["table", "format", "bind"]
for part in parts {
    try {
        switch part {
            case "table":  PartTable()
            case "format": PartFormat()
            case "bind":   PartBind()
            default:       Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " " e.Extra " line " e.Line, false)
}
Out({summary: "keyboard-test", checks: CHECKS, fails: FAILS, pass: FAILS = 0})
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

Pairs(table) {
    s := ""
    for r in table
        s .= r[1] " " (r[2] is Func ? r[2].Name : r[2]) "`n"
    return s
}

HotkeyExists(name) {
    try {
        Hotkey(name, , "On")
        return true
    }
    return false
}

PartTable() {
    Check("table: 35 rows, keys and actions as the design's section 2, in order", KeyboardKeys.Length = 35 && Pairs(KeyboardKeys) == Pairs(EXPECT)
        , {rows: KeyboardKeys.Length})
    count := Map()
    for r in KeyboardKeys
        count[r[2].Name] := (count.Has(r[2].Name) ? count[r[2].Name] : 0) + 1
    bad := ""
    for L in Snap.Layouts
        if !count.Has("Snap" L.name) || count["Snap" L.name] != 1
            bad .= L.name " "
    for S in SnapSplit.Splits
        if !count.Has("SnapSplit" S.name) || count["SnapSplit" S.name] != 1
            bad .= "Split" S.name " "
    if !count.Has("SnapOpenPicker") || count["SnapOpenPicker"] != 1
        bad .= "OpenPicker "
    Check("table: every layout (" Snap.Layouts.Length "), every multi-window layout (" SnapSplit.Splits.Length ") and the picker exactly once"
        , bad = "" && Snap.Layouts.Length + SnapSplit.Splits.Length + 1 = 35, {bad: bad})
    ; at load: nothing in Shortcut.Bound (no hotkeys.ahk here), so every row was bound
    miss := ""
    for r in KeyboardKeys {
        id := Shortcut.Id(r[1])
        if !Shortcut.Keyboard.Has(id) || Shortcut.Keyboard[id].action != r[2].Name || Shortcut.Keyboard[id].hotkey != r[1]
            miss .= r[1] " "
    }
    Check("table: at load all 35 bound, in Shortcut.Keyboard with their action, none skipped, Shortcut.Bound untouched"
        , LOADED.keyboard = 35 && LOADED.skipped = 0 && LOADED.bound = 0 && miss = "", {loaded: LOADED, missing: miss})
    Check("table: the display names (Shortcut.ActionText)", Shortcut.ActionText("SnapLeftTwoThirds") = "Left Two Thirds"
        && Shortcut.ActionText("SnapSplitTopBottom") = "Split Top Bottom" && Shortcut.ActionText("SnapOpenPicker") = "Open Picker"
        && Shortcut.ActionText("SnapFull") = "Full")
}

; ---------------------------------------------------------------- format: the file as Keymap Studio reads it

Lines(path) => StrSplit(FileRead(path, "UTF-8"), "`n", "`r")

; the rows between `opener` and the first closer after it; throws naming the line on anything else.
; join: a line whose trimmed text starts with "," continues the previous row (SplitRows' SixWay)
TableRows(lns, opener, rowRe, file, closer, join := false) {
    start := 0
    for i, ln in lns
        if RegExMatch(ln, opener) {
            if start
                throw Error(file ": a second table opener on line " i)
            start := i
        }
    if !start
        throw Error(file ": no table opener")
    rows := [], i := start
    loop {
        i++
        if i > lns.Length
            throw Error(file ": no table closer")
        ln := lns[i]
        if RegExMatch(ln, closer)
            break
        if Trim(ln) = "" || RegExMatch(ln, "^\s*;")
            continue
        if join && SubStr(LTrim(ln), 1, 1) = "," && rows.Length {
            rows[rows.Length].text .= " " Trim(ln)
            continue
        }
        rows.Push({text: ln, line: i})
    }
    for r in rows {
        if !RegExMatch(r.text, rowRe, &m)
            throw Error(file " line " r.line ": cannot read this row: " Trim(r.text))
        r.m := m
    }
    return rows
}

; a fraction rounded to 4 decimals, written short: 0, 0.25, 0.3333, 1 (as the Studio stores it)
R4(v) {
    s := RTrim(RTrim(Format("{:.4f}", v), "0"), ".")
    return s = "" ? "0" : s
}
RectText(cols, rows, col, row, cs, rs) => R4((col - 1) / cols) "," R4((row - 1) / rows) "," R4(cs / cols) "," R4(rs / rows)

PartFormat() {
    root := A_ScriptDir "\.."
    ; keyboard-keys.ahk
    kk := TableRows(Lines(root "\keyboard-keys.ahk"), KEYS_OPENER, KEYS_ROW, "keyboard-keys.ahk", CLOSER_KEYS)
    got := [], dupMods := ""
    for r in kk {
        got.Push([r.m[1] r.m[2], r.m[3]])
        seen := ""
        for c in StrSplit(r.m[1])
            if InStr(seen, c)
                dupMods .= r.line " "
            else
                seen .= c
    }
    Check("format: keyboard-keys.ahk read as text gives the loaded table's 35 rows", got.Length = 35 && Pairs(got) == Pairs(KeyboardKeys) && dupMods = ""
        , {rows: got.Length, modifierTwice: dupMods})
    ; the same file with its closer indented, and with a second opener: errors under this grammar, as in the Studio
    lns := Lines(root "\keyboard-keys.ahk"), at := 0
    for i, ln in lns
        if ln == "]"
            at := i
    ind := lns.Clone(), ind[at] := "    ]"
    twice := lns.Clone(), twice.InsertAt(at + 1, "KeyboardKeys := [", "]")
    e1 := e2 := ""
    try TableRows(ind, KEYS_OPENER, KEYS_ROW, "keyboard-keys.ahk", CLOSER_KEYS)
    catch as e
        e1 := e.Message
    try TableRows(twice, KEYS_OPENER, KEYS_ROW, "keyboard-keys.ahk", CLOSER_KEYS)
    catch as e
        e2 := e.Message
    Check("format: keyboard-keys.ahk's closer must be in column 0, and a second table opener is an error"
        , at && e1 != "" && InStr(e2, "a second table opener"), {closerLine: at, indented: e1, secondOpener: e2})
    ; LayoutRows of lib\snap.ahk
    lr := TableRows(Lines(root "\lib\snap.ahk"), "^\s*static LayoutRows\s*:=\s*\["
        , '^\s*\["(\w+)",\s*"[^"]*",\s*"[^"]*",\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)\],?\s*(;.*)?$', "lib\snap.ahk", CLOSER_LIB)
    rect := Map(), bad := ""
    for i, r in lr {
        m := r.m, rect[m[1]] := RectText(m[2], m[3], m[4], m[5], m[6], m[7])
        L := i <= Snap.Layouts.Length ? Snap.Layouts[i] : ""
        if !L || L.name != m[1] || rect[m[1]] != RectText(L.cols, L.rows, L.col, L.row, L.colSpan, L.rowSpan)
            bad .= m[1] " "
    }
    Check("format: LayoutRows read as text: every line a row, the loaded layouts' names and cells", lr.Length = Snap.Layouts.Length && bad = ""
        , {rows: lr.Length, bad: bad})
    ; SplitRows of lib\snap-split.ahk
    sr := TableRows(Lines(root "\lib\snap-split.ahk"), "^\s*static SplitRows\s*:=\s*\["
        , '^\s*\["(\w+)",\s*"[^"]*",\s*\[(.*)\]\],?\s*(;.*)?$', "lib\snap-split.ahk", CLOSER_LIB, true)
    pics := Map(), bad := ""
    for i, r in sr {
        name := r.m[1], list := [], rest := r.m[2]
        while rest != "" {
            if RegExMatch(rest, '^\s*"(\w+)"\s*(,|$)', &q) {
                if !rect.Has(q[1])
                    throw Error("lib\snap-split.ahk line " r.line ": unknown layout " q[1])
                list.Push(rect[q[1]])
            } else if RegExMatch(rest, '^\s*\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*(,|$)', &q)
                list.Push(RectText(q[1], q[2], q[3], q[4], q[5], q[6]))
            else
                throw Error("lib\snap-split.ahk line " r.line ": cannot read the place " rest)
            rest := SubStr(rest, q.Len[0] + 1)
        }
        pics[name] := list
        S := i <= SnapSplit.Splits.Length ? SnapSplit.Splits[i] : ""
        ok := S && S.name = name && S.places.Length = list.Length
        if ok
            for k, P in S.places
                ok := ok && list[k] = RectText(P.cols, P.rows, P.col, P.row, P.colSpan, P.rowSpan)
        if !ok
            bad .= name " "
    }
    Check("format: SplitRows read as text (SixWay's continuation joined): the loaded splits' names and places in fill order"
        , sr.Length = SnapSplit.Splits.Length && bad = "", {rows: sr.Length, bad: bad})
    ; a few pictures of the design's section 2, as the Studio computes them from the text
    J6 := ""
    for t in pics["SixWay"]
        J6 .= t " / "
    Check("format: pictures from the text (Left Third, Left Two Thirds, Right Fourth, Split Six Way)"
        , rect["LeftThird"] = "0,0,0.3333,1" && rect["LeftTwoThirds"] = "0,0,0.6667,1" && rect["RightFourth"] = "0.75,0,0.25,1"
        && J6 = "0,0,0.3333,0.5 / 0.3333,0,0.3333,0.5 / 0.6667,0,0.3333,0.5 / 0,0.5,0.3333,0.5 / 0.3333,0.5,0.3333,0.5 / 0.6667,0.5,0.3333,0.5 / "
        , {leftThird: rect["LeftThird"], leftTwoThirds: rect["LeftTwoThirds"], rightFourth: rect["RightFourth"], sixWay: J6})
}

; ---------------------------------------------------------------- bind: KeyboardKeysBind on made-up tables

NotASnap(*) => 0

Throws(table, &msg := "") {
    msg := ""
    try {
        KeyboardKeysBind(table)
        return false
    } catch ValueError as e {
        msg := e.Message
        return true
    }
}

PartBind() {
    savedBound := Shortcut.Bound, savedKb := Shortcut.Keyboard, savedSkip := Shortcut.KeyboardSkipped, savedNotify := Snap.Notify
    Snap.Notify := "off"                                       ; no tooltip on the test desktop
    try {
        Shortcut.Bound := [], Shortcut.Keyboard := Map(), Shortcut.KeyboardSkipped := Map()
        ; each bad table starts with good rows on chords nothing else here binds (Ctrl+Win+F14 to F18, a layout's
        ; with its key-up helper): after the throw none of them may exist as a hotkey
        cases := [["a plain key (no modifiers of its own)", [["^#F14", SnapFull], ["Left", SnapLeftHalf]], "row 2"]
            , ["a key alone ($F13)", [["^#F15", SnapSplitSixWay], ["$F13", SnapFull]], "own modifiers"]
            , ["a key AutoHotkey does not know", [["^#F16", SnapFull], ["^!+F99", SnapFull]], "own modifiers"]
            , ["a function that is not a snap", [["^#F17", SnapOpenPicker], ["^#F21", NotASnap]], "unknown action NotASnap"]
            , ["a layout name as a string", [["^#F18", SnapLeftThird], ["^#F20", "Full"]], "unknown action"]
            , ["the same chord twice, modifiers in another order", [["^#F18", SnapFull], ["^#F15", SnapSplitTopBottom], ["#^F18", SnapTopHalf]], "is also row 1"]]
        for c in cases {
            ok := Throws(c[2], &msg)
            live := ""
            for row in c[2]
                if row[1] is String && SubStr(row[1], 1, 2) = "^#" && (HotkeyExists(row[1]) || HotkeyExists("~*" SubStr(row[1], 3) " up"))
                    live .= row[1] " "
            Check("bind: " c[1] " throws, naming it, and binds nothing (no row is a hotkey, none recorded)"
                , ok && InStr(msg, c[3]) && Shortcut.Keyboard.Count = 0 && Shortcut.KeyboardSkipped.Count = 0 && live = ""
                , {message: msg, live: live})
        }
        ; hotkeys.ahk already has two of the chords (written in another order there)
        Shortcut.Bound := ["+^!F13", "^!+F24"]
        KeyboardKeysBind([["^!+F13", SnapFull], ["^#F19", SnapLeftThird], ["^#F20", SnapSplitSixWay], ["^#F21", SnapOpenPicker], ["^!+F24", SnapSplitFourWay]])
        sk := SnapKeyboard.Skipped
        Check("bind: rows whose chord is in Shortcut.Bound are skipped and listed", sk.Length = 2 && sk[1].key = "^!+F13" && sk[1].action = "SnapFull"
            && sk[2].key = "^!+F24" && sk[2].action = "SnapSplitFourWay", {skipped: sk.Length})
        Check("bind: the message names the first and counts the rest"
            , SnapKeyboard.Message = "keyboard-keys.ahk: Ctrl+Alt+Shift+F13 and 1 more are already shortcuts in hotkeys.ahk; skipped.", {message: SnapKeyboard.Message})
        kb := Shortcut.Keyboard, ks := Shortcut.KeyboardSkipped
        Check("bind: the others are in Shortcut.Keyboard with their action, the skipped ones are not", kb.Count = 3
            && kb[Shortcut.Id("^#F19")].action = "SnapLeftThird" && kb[Shortcut.Id("^#F20")].action = "SnapSplitSixWay"
            && kb[Shortcut.Id("^#F21")].action = "SnapOpenPicker" && !kb.Has(Shortcut.Id("^!+F13")), {count: kb.Count})
        Check("bind: the skipped ones are in Shortcut.KeyboardSkipped with their action (the editor warns about them)"
            , ks.Count = 2 && ks[Shortcut.Id("^!+F13")].action = "SnapFull" && ks[Shortcut.Id("^!+F24")].action = "SnapSplitFourWay"
            , {count: ks.Count})
        Check("bind: they are live hotkeys (a layout key also its key-up helper)", HotkeyExists("^#F19") && HotkeyExists("^#F20")
            && HotkeyExists("~*F20 up") && HotkeyExists("^#F21"))
        Check("bind: Shortcut.Bound is left as hotkeys.ahk made it", Shortcut.Bound.Length = 2)
        Shortcut.Bound := ["^#F19"]
        KeyboardKeysBind([["^#F19", SnapLeftThird]])
        Check("bind: one skipped: the message names it", SnapKeyboard.Message = "keyboard-keys.ahk: Ctrl+Win+F19 is already a shortcut in hotkeys.ahk; skipped."
            , {message: SnapKeyboard.Message})
        Shortcut.Bound := []
        KeyboardKeysBind([["^#F19", SnapLeftThird]])
        Check("bind: none skipped: no message; bound again, the row leaves Shortcut.KeyboardSkipped"
            , SnapKeyboard.Skipped.Length = 0 && SnapKeyboard.Message = "" && !Shortcut.KeyboardSkipped.Has(Shortcut.Id("^#F19"))
            && Shortcut.Keyboard.Has(Shortcut.Id("^#F19")))
    } finally
        Shortcut.Bound := savedBound, Shortcut.Keyboard := savedKb, Shortcut.KeyboardSkipped := savedSkip, Snap.Notify := savedNotify
}
