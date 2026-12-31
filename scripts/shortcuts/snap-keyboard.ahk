#Requires AutoHotkey v2.0
; snap-keyboard.ahk -- binds keyboard-keys.ahk: a second set of keys for the window snaps, the chords Dan's QMK
; keyboards send (Ctrl+Shift+Alt+F13 and the like). A row names the same global function hotkeys.ahk binds:
; a single-window snap (Snap<Layout>, lib\snap.ahk), a multi-window layout (SnapSplit<Split>,
; lib\snap-split.ahk) or the layout picker (SnapOpenPicker, scripts\windows\snap-picker.ahk).
;
;   #Include scripts\shortcuts\snap-keyboard.ahk          ; in main.ahk, with the other libraries
;   KeyboardKeysBind(KeyboardKeys)          ; the last line of keyboard-keys.ahk, which main.ahk includes last
;
; Every key carries its own modifiers ("^!+F13"); there is no shared modifier here. The shortcut editor does
; not list or change these keys. A chord that hotkeys.ahk already binds stays hotkeys.ahk's: that row is
; skipped and named in a tooltip at start. The keys are recorded in Shortcut.Keyboard (the skipped ones in
; Shortcut.KeyboardSkipped), never in Shortcut.Bound: the editor compares Bound with the rows of hotkeys.ahk,
; and reads both maps to warn when a row of hotkeys.ahk has one of these chords or is given one.
#Include %A_LineFile%\..\..\windows\snap-picker.ahk
#Include %A_LineFile%\..\..\..\lib\snap-split.ahk

class SnapKeyboard {
    static Skipped := []             ; [{key, action}]: rows of the last KeyboardKeysBind left out (hotkeys.ahk has the chord)
    static Message := ""             ; the tooltip that named them; "" when none was skipped

    ; "single", "split" or "picker" for an action function; "" for anything else
    static Kind(action) {
        if !(action is Func)
            return ""
        name := action.Name
        if SubStr(name, 1, 9) = "SnapSplit" && SnapSplit.SplitIndex.Has(SubStr(name, 10))
            return "split"
        if SubStr(name, 1, 4) = "Snap" && Snap.LayoutIndex.Has(SubStr(name, 5))
            return "single"
        if name = "SnapOpenPicker"
            return "picker"
        return ""
    }
}

; Bind a table of [key, action] rows (keyboard-keys.ahk). Every row is checked before any is bound, so a
; mistake in the file binds none of them and AutoHotkey's error box names the row: a key without its own
; modifiers or that AutoHotkey does not know, an action that is not a snap, a layout or the picker, the same
; chord twice.
KeyboardKeysBind(table) {
    SnapKeyboard.Skipped := [], SnapKeyboard.Message := ""
    rows := [], seen := Map()
    for i, row in table {
        if !(row is Array) || row.Length != 2
            throw ValueError("keyboard-keys.ahk: row " i " is not [key, action]", -1)
        key := row[1], action := row[2]
        what := "keyboard-keys.ahk: row " i " (" (key is String ? '"' key '"' : "not a string") ")"
        p := key is String ? Shortcut.Parse(key) : ""
        if !IsObject(p) || !(p.ok && p.own && p.mods != "")
            throw ValueError(what ": a key here needs its own modifiers (^ ! + #) and then a key AutoHotkey knows", -1)
        kind := SnapKeyboard.Kind(action)
        if kind = ""
            throw ValueError("keyboard-keys.ahk: unknown action " (action is Func ? action.Name : Type(action)) " in row " i
                . "; use Snap<Layout>, SnapSplit<Split> or SnapOpenPicker", -1)
        id := Shortcut.Id(key)
        if seen.Has(id)
            throw ValueError(what ": " Shortcut.Text(key) " is also row " seen[id], -1)
        seen[id] := i
        rows.Push({key: key, action: action, kind: kind, id: id})
    }
    taken := Map()
    for hk in Shortcut.Bound
        taken[Shortcut.Id(hk)] := true
    for r in rows {
        if taken.Has(r.id) {                                   ; hotkeys.ahk wins
            SnapKeyboard.Skipped.Push({key: r.key, action: r.action.Name})
            Shortcut.RegisterKeyboard(r.key, r.action.Name, true)   ; so the editor still warns about it
            continue
        }
        switch r.kind {
            case "single":
                Hotkey(r.key, _SnapTapped(_SnapHotkeyAction(r.action)))
            case "split":                                      ; as SnapSplitBind does: a held key splits once
                SnapSplit.Init()
                k := Shortcut.Key(r.key)
                Hotkey(r.key, _SnapTapped(_SnapSplitAction(k, r.action)), "B")
                Hotkey("~*" k " up", _SnapSplitRelease(k))
            case "picker":                                     ; held down, its key's repeats do nothing
                Hotkey(r.key, (thisHotkey) => SnapOpenPicker(thisHotkey))
        }
        Shortcut.RegisterKeyboard(r.key, r.action.Name)
    }
    n := SnapKeyboard.Skipped.Length
    if n {
        first := Shortcut.Text(SnapKeyboard.Skipped[1].key)
        SnapKeyboard.Message := n = 1
            ? "keyboard-keys.ahk: " first " is already a shortcut in hotkeys.ahk; skipped."
            : "keyboard-keys.ahk: " first " and " (n - 1) " more are already shortcuts in hotkeys.ahk; skipped."
        if Snap.Notify != "off" {
            ToolTip(SnapKeyboard.Message, , , 17)
            SetTimer(() => ToolTip(, , , 17), -3000)
        }
    }
}

; The hotkey action, run with Snap._tapped set: the snap must not press a held Ctrl again (Snap._MaskMenu).
_SnapTapped(action) {
    return Tapped
    Tapped(*) {
        Snap._tapped := true
        try
            action()
        finally
            Snap._tapped := false
    }
}
