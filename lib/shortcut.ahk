#Requires AutoHotkey v2.0
; shortcut.ahk -- the one place that understands the key strings of hotkeys.ahk (docs/shortcut-editor-design.md
; section 4.2 and 4.3). The bind functions, the picker's key hints, the saved arrangements' tooltip and the
; shortcut editor all go through it, so they cannot disagree.
;
;   "Left", "u", ","     plain key: bound under the shared modifier (SnapModifier "^#!" -> "^#!Left")
;   "^!q", "#+Left"      own chord: its own modifiers, each of ^ # ! + once, then the key; bound as written
;   "$F13"               own chord with no modifier: the key alone ($ = AutoHotkey's keyboard hook prefix)
;
; A string of one character is always a plain key ("+" is the plus key). Anything else in front of the key
; (< > * ~, $ together with a modifier), " & ", " up" or a space makes the string unsupported.

class Shortcut {
    static Bound := []               ; every shortcut the bind functions registered, as Hotkey() strings
    ; Id -> {hotkey, action}: the chords keyboard-keys.ahk bound (KeyboardKeysBind, scripts\shortcuts\snap-keyboard.ahk), with
    ; the name of the function each one calls. Kept apart from Bound, which the shortcut editor compares with
    ; the rows of hotkeys.ahk; the editor reads this map to warn before a row of hotkeys.ahk takes one of them.
    static Keyboard := Map()
    ; Id -> {hotkey, action}: the rows of keyboard-keys.ahk that were skipped because hotkeys.ahk already has
    ; their chord. With Keyboard, every row of that file: the editor warns about both.
    static KeyboardSkipped := Map()

    ; {ok, own, mods, key, why}: mods as written; own true for an own chord; ok false with why
    ; ("unsupported", "unknown key"). A string that is fine but names a key AutoHotkey does not know has
    ; ok false, why "unknown key", and still mods / key / own filled in.
    static Parse(str) {
        r := {ok: false, own: false, mods: "", key: "", why: ""}
        if str = "" {
            r.why := "unsupported"
            return r
        }
        if StrLen(str) = 1 {
            r.key := str
        } else if SubStr(str, 1, 1) = "$" {
            rest := SubStr(str, 2)
            if rest = "" || RegExMatch(rest, "[\^#!+<>*~$&\s]") && StrLen(rest) > 1 {
                r.why := "unsupported"
                return r
            }
            r.own := true, r.key := rest
        } else if RegExMatch(str, "^([\^#!+]+)(.+)$", &m) {
            seen := ""
            for c in StrSplit(m[1]) {
                if InStr(seen, c) {
                    r.why := "unsupported"
                    return r
                }
                seen .= c
            }
            if StrLen(m[2]) > 1 && RegExMatch(m[2], "[\^#!+<>*~$&\s]") {
                r.why := "unsupported"
                return r
            }
            r.own := true, r.mods := m[1], r.key := m[2]
        } else {
            if RegExMatch(str, "[<>*~$&\s]") || RegExMatch(str, "i)\sup$") {
                r.why := "unsupported"
                return r
            }
            r.key := str
        }
        if !this.KnownKey(r.key) {
            r.why := "unknown key"
            return r
        }
        r.ok := true
        return r
    }

    static KnownKey(name) {
        try
            return GetKeyVK(name) || GetKeySC(name)
        return false
    }

    ; the string for Hotkey(): an own chord itself, a plain key under the modifier
    static Hotkey(modifier, str) {
        p := this.Parse(str)
        return p.own ? str : modifier str
    }

    ; the key without modifiers ("Left"), for the "~*" key " up" helpers
    static Key(str) {
        k := this.Parse(str).key
        return k != "" ? k : str
    }

    ; a full hotkey string ("^#!Left", "$F13", "^!q") -> {mods, key}
    static Split(hotkey) {
        if SubStr(hotkey, 1, 1) = "$" && StrLen(hotkey) > 1
            return {mods: "", key: SubStr(hotkey, 2)}
        if StrLen(hotkey) > 1 && RegExMatch(hotkey, "^([\^#!+]+)(.+)$", &m)
            return {mods: m[1], key: m[2]}
        return {mods: "", key: hotkey}
    }

    ; "Ctrl+Win+Alt+Left": the modifiers spelled out in the order written, joined by "+"
    static Text(hotkey) {
        s := this.Split(hotkey)
        return this.ModText(s.mods) this.KeyText(s.key)
    }

    static ModText(mods, joiner := "+") {
        out := ""
        for c in StrSplit(mods)
            out .= (c = "^" ? "Ctrl" : c = "#" ? "Win" : c = "!" ? "Alt" : c = "+" ? "Shift" : "") joiner
        return out
    }

    ; a key name as a person reads it: one character upper-cased, Escape -> Esc, PgUp / PgDn -> Page Up /
    ; Page Down, "_" -> a space, vkNN -> its name; other names as written
    static KeyText(key) {
        if RegExMatch(key, "i)^vk[0-9a-f]{2}$") {
            n := ""
            try n := GetKeyName(key)
            if n != "" && n != key
                key := n
        }
        if StrLen(key) = 1
            return StrUpper(key)
        if key = "Escape"
            return "Esc"
        if key = "PgUp"
            return "Page Up"
        if key = "PgDn"
            return "Page Down"
        return StrReplace(key, "_", " ")
    }

    ; for comparing chords: the modifiers in the order ^ # ! +, then the key's virtual-key and scan code.
    ; "^#!u" and "#^!U" have the same id.
    static Id(hotkey) {
        s := this.Split(hotkey)
        return this.SortMods(s.mods) "|" this.KeyId(s.key)
    }

    static KeyId(key) {
        vk := 0, sc := 0
        try vk := GetKeyVK(key), sc := GetKeySC(key)
        if !vk && !sc
            return "?" StrLower(key)
        return Format("{:02X}.{:03X}", vk, sc)
    }

    static SortMods(mods) {
        out := ""
        for c in ["^", "#", "!", "+"]
            if InStr(mods, c)
                out .= c
        return out
    }

    ; the modifier symbols for key names (LControl, RWin, ...): left and right are the same modifier
    static Mods(keyNames) {
        have := ""
        for name in keyNames
            have .= this.ModChar(name)
        return this.SortMods(have)
    }

    static ModChar(name) => name ~= "i)(Control|Ctrl)$" ? "^" : name ~= "i)Win$" ? "#" : name ~= "i)Alt$" ? "!" : name ~= "i)Shift$" ? "+" : ""

    ; A captured key name -> the name the editor writes: GetKeyName's name; a letter lower-case; a key whose
    ; name would be read as a modifier or a quote, a backtick, or not ASCII (another keyboard layout): vkNN
    static WriteName(name, vk) {
        if StrLen(name) = 1 && InStr("^#!+<>*~$&`"``", name) || RegExMatch(name, "[^\x21-\x7E]") || name = ""
            return Format("vk{:02X}", vk)
        if StrLen(name) = 1
            return StrLower(name)
        return name
    }

    ; the key string to write for a captured chord (mods in ^ # ! + order, key name) under the pending shared
    ; modifier: the plain key when the modifiers are exactly the shared ones; else the chord; "$" + key alone
    static ForChord(mods, key, shared) {
        mods := this.SortMods(mods)
        if mods = this.SortMods(shared)
            return key
        if mods = ""
            return "$" key
        return mods key
    }

    static Register(hotkey) => this.Bound.Push(hotkey)

    ; a row of keyboard-keys.ahk: bound (Keyboard), or skipped because hotkeys.ahk has its chord (KeyboardSkipped)
    static RegisterKeyboard(hotkey, action, skipped := false) {
        id := this.Id(hotkey)
        into := skipped ? this.KeyboardSkipped : this.Keyboard
        other := skipped ? this.Keyboard : this.KeyboardSkipped
        if other.Has(id)                                       ; a later KeyboardKeysBind call decides
            other.Delete(id)
        into[id] := {hotkey: hotkey, action: action}
    }

    ; an action function's name as a person reads it: without its leading "Snap", a space before every capital
    ; that follows a lower-case letter or a digit ("SnapLeftTwoThirds" -> "Left Two Thirds"). Keymap Studio
    ; names the keyboard's keys by the same rule.
    static ActionText(name) => RegExReplace(RegExReplace(name, "^Snap"), "(?<=[a-z0-9])(?=[A-Z])", " ")
}
