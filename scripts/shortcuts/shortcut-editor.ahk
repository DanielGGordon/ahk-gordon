#Requires AutoHotkey v2.0
; shortcut-editor.ahk -- a window that lists every shortcut of hotkeys.ahk, changes one when you press the new
; keys, writes the changed key strings into hotkeys.ahk (a line-level edit) and restarts the script.
; Specification: docs/shortcut-editor-design.md.
;
;   #Include scripts\shortcuts\shortcut-editor.ahk       ; in main.ahk, BEFORE hotkeys.ahk (its top-level code guards the
;                                          ; start that follows an Apply, section 8.3)
;   ShortcutEditorBind(SnapModifier, ShortcutEditorKey, A_LineFile)      ; the last line of hotkeys.ahk
;
; One window with a caption, no controls: drawn with GDI rectangles and DrawTextW into an off-screen bitmap in
; physical pixels, as the layout picker is, in the picker's palette. Created at the first opening, hidden
; afterwards.
;
; Started on its own (double-click on this file), it opens the editor of the running main.ahk, starting main.ahk
; first when it is not running, and exits: the editor has to live in main.ahk, which owns the keys it changes.
#Include %A_LineFile%\..\..\windows\snap-picker.ahk
#Include %A_LineFile%\..\..\..\lib\snap-split.ahk       ; the layouts' labels (SnapSplit.SplitIndex)

if A_LineFile = A_ScriptFullPath
    ShortcutEditorLaunch()                     ; does not return
ShortcutEditor.StartCheck()

class ShortcutEditor {
    ; ---------------------------------------------------------------- settings
    static File := ""                ; the file it edits: the `file` argument of ShortcutEditorBind (A_LineFile of hotkeys.ahk)
    static LogFile := ""             ; JSON lines; "" at bind = the environment variable SNAP_EDITOR_LOG (normally unset)
    static Validate := true          ; check the new file with AutoHotkey's /Validate before the restart
    static CaptureIdleMs := 15000    ; a capture with no key event for this long ends

    ; ---------------------------------------------------------------- state (read-only for callers)
    static IsOpen := false
    static Hwnd := 0
    static State := "list"           ; list, wait, listen, confirm, drain, question, applying
    static Model := ""               ; {rows, readOnly, why, lines, ...} with the pending keys in rows[i].key
    static Items := []               ; the list's lines: {kind: "group", name} or {kind: "row", r}
    static Cur := ""                 ; "row:<i>" or "btn:<name>" (name: reset, cancel, apply, use, cdefault, ccancel, keep, discard)
    static CurBy := "keys"
    static Scroll := 0               ; pixels
    static Detail := "", Summary := "", Banner := "", BannerKind := ""
    static Found := Map()            ; row index -> [{id, kind, text}]
    static Snapshot := ""            ; the bytes of hotkeys.ahk when the script started (a Buffer)
    static Modifier := "^#!", Key := "s"

    ; ---------------------------------------------------------------- the defaults (section 4.4)
    static Defaults := Map(
        "modifier", "^#!", "picker", "Space", "clipboard", "#v", "editor", "s",
        "SnapKeys/SnapLeftHalf", "Left", "SnapKeys/SnapRightHalf", "Right", "SnapKeys/SnapTopHalf", "Up",
        "SnapKeys/SnapBottomHalf", "Down", "SnapKeys/SnapTopLeftQuarter", "u", "SnapKeys/SnapTopRightQuarter", "i",
        "SnapKeys/SnapBottomLeftQuarter", "j", "SnapKeys/SnapBottomRightQuarter", "k", "SnapKeys/SnapLeftThird", "d",
        "SnapKeys/SnapCenterThird", "f", "SnapKeys/SnapRightThird", "g", "SnapKeys/SnapLeftTwoThirds", "e",
        "SnapKeys/SnapRightTwoThirds", "t", "SnapKeys/SnapLeftFourth", "c", "SnapKeys/SnapCenterHalf", "v",
        "SnapKeys/SnapRightFourth", "b", "SnapKeys/SnapTopThird", "y", "SnapKeys/SnapMiddleThird", "h",
        "SnapKeys/SnapBottomThird", "n", "SnapKeys/SnapTopTwoThirds", "o", "SnapKeys/SnapBottomTwoThirds", "l",
        "SnapKeys/SnapTopLeftSixth", "7", "SnapKeys/SnapTopCenterSixth", "8", "SnapKeys/SnapTopRightSixth", "9",
        "SnapKeys/SnapBottomLeftSixth", "m", "SnapKeys/SnapBottomCenterSixth", ",", "SnapKeys/SnapBottomRightSixth", ".",
        "SnapKeys/SnapFull", "Enter",
        "SnapSplitKeys/SnapSplitTopBottom", "1", "SnapSplitKeys/SnapSplitLeftRight", "2",
        "SnapSplitKeys/SnapSplitThreeColumns", "3", "SnapSplitKeys/SnapSplitFourWay", "4",
        "SnapSplitKeys/SnapSplitWideCenter", "5", "SnapSplitKeys/SnapSplitSixWay", "6",
        "SnapSaveKeys/restore/1", "F1", "SnapSaveKeys/restore/2", "F2", "SnapSaveKeys/restore/3", "F3",
        "SnapSaveKeys/save/1", "F5", "SnapSaveKeys/save/2", "F6", "SnapSaveKeys/save/3", "F7")

    ; ---------------------------------------------------------------- chords Windows owns (section 7)
    ; [hotkey, what Windows does]; "digit" rows stand for 0 to 9. From Microsoft's "Keyboard shortcuts in
    ; Windows" (Windows 11), read 2026-11-18; the rows after "also" from its Magnifier, Narrator, Game Bar
    ; and virtual-desktop pages.
    static WindowsKeys := [
        ["#a", "quick settings"], ["#b", "focus the notification area"], ["#c", "Copilot (or search)"],
        ["#d", "show or hide the desktop"], ["#e", "File Explorer"], ["#f", "Feedback Hub"], ["#g", "Game Bar"],
        ["#h", "voice typing"], ["#i", "Settings"], ["#j", "Recall, or focus a Windows tip"], ["#k", "Cast"],
        ["#m", "minimize all windows"], ["#n", "notification centre and calendar"], ["#o", "lock the screen orientation"],
        ["#p", "choose a display mode"], ["#q", "search"], ["#s", "search"], ["#r", "Run"],
        ["#t", "cycle through the taskbar's apps"], ["#u", "Accessibility settings"], ["#v", "clipboard history"],
        ["#w", "Widgets"], ["#x", "the Quick Link menu"], ["#y", "switch input between Mixed Reality and the desktop"],
        ["#z", "snap layouts"], ["#digit", "open or switch to the taskbar app in that place"],
        ["#Left", "snap the window to the left half"], ["#Right", "snap the window to the right half"],
        ["#Up", "maximize the window"], ["#Down", "restore or minimize the window"],
        ["#Home", "minimize all windows but the active one"], ["#Tab", "Task View"], ["#Space", "next input language"],
        ["#,", "peek at the desktop"], ["#.", "emoji panel"], ["#vkBA", "emoji panel"], ["#/", "IME reconversion"],
        ["#Pause", "Settings, System, About"], ["#PrintScreen", "save a screenshot to Pictures"],
        ["#Escape", "close Magnifier"], ["#=", "Magnifier, zoom in"], ["#NumpadAdd", "Magnifier, zoom in"],
        ["#-", "Magnifier, zoom out"], ["#NumpadSub", "Magnifier, zoom out"],
        ["#+Left", "move the window to the next monitor"], ["#+Right", "move the window to the next monitor"],
        ["#+Up", "stretch the window to the top and bottom"], ["#+Down", "restore the stretched window"],
        ["#+a", "focus a Windows tip"], ["#+m", "restore minimized windows"], ["#+r", "record a region of the screen"],
        ["#+s", "capture a region of the screen"], ["#+t", "cycle backwards through the taskbar's apps"],
        ["#+v", "cycle through notifications"], ["#+Space", "previous input language"],
        ["#+Enter", "a UWP app full screen"], ["#+digit", "a new instance of the taskbar app in that place"],
        ["^#c", "colour filters"], ["^#f", "search for devices on the network"], ["^#q", "Quick Assist"],
        ["^#v", "sound output in quick settings"], ["^#Enter", "Narrator"], ["^#Space", "the input method used before"],
        ["^#digit", "the last active window of the taskbar app in that place"],
        ["^#+b", "wake the screen, restart the graphics driver"], ["^#+digit", "the taskbar app in that place as administrator"],
        ["#!b", "HDR on or off"], ["#!d", "date and time"], ["#!h", "focus the voice typing keyboard"],
        ["#!k", "mute the microphone in a call"], ["#!Up", "snap the window to the top half"],
        ["#!Down", "snap the window to the bottom half"], ["#!Enter", "taskbar settings"],
        ["#!digit", "the jump list of the taskbar app in that place"],
        ["^#!+w", "the Office key: Word"], ["^#!+t", "the Office key: Teams"], ["^#!+y", "the Office key: Viva Engage"],
        ["^#!+o", "the Office key: Outlook"], ["^#!+p", "the Office key: PowerPoint"], ["^#!+d", "the Office key: OneDrive"],
        ["^#!+l", "the Office key: LinkedIn"], ["^#!+x", "the Office key: Excel"], ["^#!+n", "the Office key: OneNote"],
        ["!Tab", "switch between windows"], ["!+Tab", "switch between windows"], ["^!Tab", "switch between windows"],
        ["!Escape", "cycle through windows"], ["!+Escape", "cycle through windows"], ["^Escape", "Start"],
        ["^+Escape", "Task Manager"], ["!F4", "close the window"], ["!Space", "the window's menu"],
        ["$PrintScreen", "capture the screen"], ["!PrintScreen", "capture the window"],
        ["^#d", "a new virtual desktop"], ["^#F4", "close the virtual desktop"], ["^#Left", "the previous virtual desktop"],
        ["^#Right", "the next virtual desktop"], ["^#l", "live captions"], ["^#m", "Magnifier settings"],
        ["^#n", "Narrator settings"], ["^#o", "the on-screen keyboard"], ["^#s", "speech recognition"],
        ["#!g", "Game Bar: record the last 30 s"], ["#!r", "Game Bar: record"], ["#!m", "Game Bar: microphone"],
        ["#!t", "Game Bar: timer"], ["#!PrintScreen", "Game Bar: screenshot"], ["#F1", "help"]]

    ; ---------------------------------------------------------------- the DIP table (section 3.6)
    static DIP := {PAD: 16, INTRO_H: 20, INTRO_GAP: 10, LIST_W: 528, LINE: 1, LINE_H: 28, LIST_LINES: 14, BAR_W: 3
        , COL_LABEL: 14, COL_GROUP: 8, COL_KEYS: 230, STATE_W: 84, STATE_GAP: 8, SB_AREA: 14, SB_W: 6, SB_MIN: 24, RING: 2
        , FOOT_GAP: 12, FOOT_PAD: 8, TEXT_H: 20, HINT_GAP: 12, BTN_GAP_TOP: 12, BTN_H: 30, BTN_PAD: 14, BTN_MIN: 76
        , BTN_GAP: 8, PAD_BOTTOM: 16, CARD_H: 230, CARD_PAD: 16, BODY: 12, TITLE: 15, BIG: 20}

    ; the editor's own colours (section 3.8), next to the picker's palette
    static Extra := Map(
        "light", {listBg: 0xFFFFFF, warn: 0x9D5D00, danger: 0xC42B1C, scroll: 0x8C8C8C},
        "dark", {listBg: 0x0F0F0F, warn: 0xFCE100, danger: 0xFF99A4, scroll: 0x7A7A7A})

    static GroupNames := ["Shared modifier", "Snapping", "Layouts", "Layout picker", "Saved arrangements", "Clipboard history", "Shortcut editor"]

    ; ---------------------------------------------------------------- internal
    static _gui := 0, _dc := 0, _bmp := 0, _bmpOld := 0, _fontOld := 0, _f := "", _fontDpi := 0, _bmpW := 0, _bmpH := 0
    static _geo := "", _pal := "", _theme := "", _rc := 0, _inited := false, _t0 := 0
    static _hover := "", _pressed := "", _mouseCapture := false, _tracking := false, _drag := ""
    static _cap := "", _waitTimer := 0, _idleTimer := 0, _fgTimer := 0, _drainTimer := 0, _aliveTimer := 0
    static _modelBytes := "", _lastPos := "", _armed := false, _applied := 0, _startBanner := "", _startBannerKind := ""
    static _btns := Map(), _flash := "", _flashKind := ""

    ; ================================================================ start (section 8.3)

    ; Top-level code of this file, before hotkeys.ahk runs: read and delete the marker an Apply left. A fresh
    ; marker that matches the file arms an OnError guard for this one start; ShortcutEditorBind disarms it.
    static StartCheck() {
        this._t0 := Win32.QPC()
        path := A_ScriptDir "\hotkeys.ahk"
        mk := path ".applied"
        if !FileExist(mk)
            return
        info := Map()
        try {
            for ln in StrSplit(FileRead(mk, "UTF-8"), "`n", "`r")
                if (p := InStr(ln, "="))
                    info[SubStr(ln, 1, p - 1)] := SubStr(ln, p + 1)
        }
        try FileDelete(mk)
        kind := info.Has("kind") ? info["kind"] : ""
        if kind = "rolledback" {
            this._startBanner := "The new shortcuts did not load (" (info.Has("msg") ? info["msg"] : "?") "), so hotkeys.ahk was put back as it was."
            this._startBannerKind := "danger"
            return
        }
        if kind != "applied"
            return
        age := 999
        try age := DateDiff(A_Now, info["time"], "Seconds")
        bytes := this._ReadBytes(path)
        if age > 30 || !IsObject(bytes) || bytes.Size != Integer(info["size"]) || this._Crc(bytes) != Integer(info["crc"])
            return
        this._applied := Integer(info["changed"])
        if this._applied < 1                ; a restart that wrote nothing has nothing to put back (8.6)
            return
        this._armed := true
        OnError(ObjBindMethod(ShortcutEditor, "_StartError"))
    }

    ; An error while the armed start runs: put the backup back, leave a "rolledback" marker and start once more.
    ; When the backup cannot be put back, a restart would only meet the same error: AutoHotkey's own error
    ; box shows it instead.
    static _StartError(e, mode) {
        if !this._armed
            return 0
        this._armed := false
        path := A_ScriptDir "\hotkeys.ahk"
        msg := StrReplace(StrReplace(e.Message (e.Extra != "" ? ": " e.Extra : ""), "`n", " "), "`r", "")
        err := this._PutBack(path)
        this._LogTo(EnvGet("SNAP_EDITOR_LOG"), "rollback", {by: "new", why: msg, putBack: err = "" ? "ok" : err})
        if err != ""
            return 0
        this._Marker(path, "kind=rolledback`nmsg=" msg)
        args := ""
        for a in A_Args
            args .= ' "' a '"'
        try Run('"' A_AhkPath '" /restart "' A_ScriptFullPath '"' args)
        ExitApp(1)
        return 1
    }

    ; ================================================================ public API

    ; ShortcutEditorBind: bind the key, the tray menu item, keep the start snapshot, finish the start check.
    static Bind(modifier, key, path) {
        this.File := path, this.Modifier := modifier, this.Key := key
        if this.LogFile = ""
            this.LogFile := EnvGet("SNAP_EDITOR_LOG")
        if EnvGet("SNAP_EDITOR_VALIDATE") = "0"                  ; tests only: the restart's own roll-back (8.2)
            this.Validate := false
        this.Snapshot := this._ReadBytes(path)
        hk := Shortcut.Hotkey(modifier, key)
        Hotkey(hk, (*) => ShortcutEditor.Open())
        Shortcut.Register(hk)
        try {
            A_TrayMenu.Insert("1&", "Edit shortcuts...", (*) => ShortcutEditor.Open())
            A_TrayMenu.Insert("2&")
            A_TrayMenu.Default := "Edit shortcuts..."
        }
        ; scripts\shortcuts\shortcut-editor.ahk started on its own asks this instance to open the window (ShortcutEditorLaunch)
        msg := DllCall("RegisterWindowMessage", "str", "ahk-gordon.OpenShortcutEditor", "uint")
        DllCall("ChangeWindowMessageFilterEx", "ptr", A_ScriptHwnd, "uint", msg, "uint", 1, "ptr", 0)
        OnMessage(msg, (*) => (SetTimer(() => ShortcutEditor.Open(), -1), 1))
        wasArmed := this._armed
        this._armed := false
        this._Log("start", {applied: this._applied, armed: wasArmed ? 1 : 0, rolledback: this._startBanner != "" ? 1 : 0})
        if wasArmed && this._applied > 0 {
            ToolTip("Shortcuts saved: " this._applied " changed. The script was restarted.", , , 18)
            SetTimer(() => ToolTip(, , , 18), -2500)
        }
        if this._startBanner != ""
            SetTimer(() => ShortcutEditor.Open(), -300)
    }

    ; Open the window, or bring it forward when it is open (pending changes stay).
    static Open(*) {
        t0 := Win32.QPC()
        if this.IsOpen {
            if Win32.IsIconic(this.Hwnd)
                DllCall("ShowWindow", "ptr", this.Hwnd, "int", 9)
            this._Foreground()
            return true
        }
        prevCritical := A_IsCritical
        Critical(1000)
        old := Win32.EnterPhysical()
        try {
            if !this._inited
                this._Init()
            this._theme := SnapPicker._ReadTheme()
            this._pal := this._Palette(this._theme)
            this._Load()
            if this._startBanner != "" {
                this.Banner := this._startBanner, this.BannerKind := this._startBannerKind
                this._startBanner := ""
            }
            ; where: the last place if it is still on a monitor, else centred on the active window's monitor
            hmon := 0
            if IsObject(this._lastPos)
                hmon := DllCall("MonitorFromPoint", "int64", (this._lastPos.y << 32) | (this._lastPos.x & 0xFFFFFFFF), "uint", 0, "ptr")
            if !hmon {
                this._lastPos := ""
                fg := DllCall("GetForegroundWindow", "ptr")
                hmon := fg ? Win32.MonitorOfWindow(fg) : DllCall("MonitorFromPoint", "int64", 0, "uint", 1, "ptr")
            }
            mi := Win32.MonitorInfo(hmon)
            dpi := Win32.MonitorDpi(hmon) || 96
            this._Prepare(dpi, mi.work)
            this.State := "list", this._cap := "", this._hover := "", this._pressed := "", this._drag := ""
            this.Scroll := 0
            this.Cur := this._FirstRow() ? "row:" this._FirstRow() : "btn:cancel", this.CurBy := "keys", this._lastRow := this.Cur
            this.Render()
            sz := this._OuterSize(dpi)
            work := mi.work
            if IsObject(this._lastPos)
                x := this._lastPos.x, y := this._lastPos.y
            else
                x := Max(work.l + (work.w - sz.w) // 2, work.l), y := Max(work.t + (work.h - sz.h) // 2, work.t)
            this._Dwm()
            Win32.SetPos(this.Hwnd, x, y, sz.w, sz.h, 0x0004 | 0x0040)        ; SWP_NOZORDER | SWP_SHOWWINDOW
            this.IsOpen := true
            this.Present()
            this._Foreground()
            DllCall("RedrawWindow", "ptr", this.Hwnd, "ptr", 0, "ptr", 0, "uint", 0x0001 | 0x0100)   ; RDW_INVALIDATE | RDW_UPDATENOW
            this._LogView()
            this._Log("open", {ms: Round(Win32.QPC() - t0, 1), dpi: dpi, theme: this._theme, rows: this.Model.rows.Length
                , readOnly: this.Model.readOnly ? 1 : 0, stale: this._stale ? 1 : 0, window: Win32.RectStr(Win32.Rect(this.Hwnd))})
            this._LogModel()
            return true
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
    }

    ; Close: with pending changes the question card first (force := true discards without asking).
    static Close(force := false, why := "close") {
        if !this.IsOpen
            return false
        if this._cap
            this._EndCapture("close")
        n := this._ChangedCount()
        if n && !force {
            this.State := "question", this.Cur := "btn:keep", this.CurBy := "keys"
            this._Redraw()
            this._Log("question", {pending: n})
            return false
        }
        r := Win32.Rect(this.Hwnd)
        if IsObject(r)
            this._lastPos := {x: r.l, y: r.t}
        this.IsOpen := false
        this.State := "list"
        if this._mouseCapture
            DllCall("ReleaseCapture"), this._mouseCapture := false
        DllCall("ShowWindow", "ptr", this.Hwnd, "int", 0)
        this._Log("close", {why: why, pending: n})
        return true
    }

    ; ---------------------------------------------------------------- the reader (section 4)

    ; {rows, readOnly, why, whyLine, lines (raw, with any `r), tableCol, ok}. rows[i]: id, group, label, line,
    ; off, len, fileKey, key, default, hasDefault, editable, why, kind (modifier, key, line), table, sep
    static Read(text) {
        static EOLC := "\s*(?:\s;.*)?"
        static KEY := '[^"``\s]+'
        static RX := Map(
            "modifier", 'i)^(\s*SnapModifier\s*:=\s*")([\^#!+]*)(")' EOLC '$',
            "picker", 'i)^(\s*SnapPickerKey\s*:=\s*")(' KEY ')(")' EOLC '$',
            "clipboard", 'i)^(\s*ClipboardHistoryKey\s*:=\s*")(' KEY ')(")' EOLC '$',
            "editor", 'i)^(\s*ShortcutEditorKey\s*:=\s*")(' KEY ')(")' EOLC '$',
            "start", 'i)^\s*(SnapKeys|SnapSplitKeys|SnapSaveKeys)\s*:=\s*\[' EOLC '$',
            "row", 'i)^(\s*\[\s*")(' KEY ')(")(\s*,\s*)([A-Za-z_]\w*|"[^"``]*")(\s*\]\s*,?)' EOLC '$',
            "saverow", 'i)^(\s*\[\s*")(' KEY ')(")(\s*,\s*)("(?:save|restore)")(\s*,\s*)(\d+)(\s*\]\s*,?)' EOLC '$',
            "end", 'i)^\s*\]' EOLC '$',
            "blank", '^\s*(;.*)?$')
        static BIND_RX := Map(
            "SnapKeys", 'i)^\s*SnapBindHotkeys\(\s*SnapModifier\s*,\s*SnapKeys\s*\)' EOLC '$',
            "SnapSplitKeys", 'i)^\s*SnapSplitBind\(\s*SnapModifier\s*,\s*SnapSplitKeys\s*\)' EOLC '$',
            "SnapSaveKeys", 'i)^\s*SnapSaveBind\(\s*SnapModifier\s*,\s*SnapSaveKeys\s*\)' EOLC '$',
            "picker", 'i)^\s*SnapPickerBind\(\s*SnapModifier\s*,\s*SnapPickerKey\s*(?:,\s*SnapKeys\s*)?\)' EOLC '$',
            "clipboard", 'i)^\s*ClipboardHistory\.Start\(\s*Shortcut\.Hotkey\(\s*SnapModifier\s*,\s*ClipboardHistoryKey\s*\)\s*\)' EOLC '$',
            "editor", 'i)^\s*ShortcutEditorBind\(\s*SnapModifier\s*,\s*ShortcutEditorKey\s*(?:,\s*A_LineFile\s*)?\)' EOLC '$')
        static TABLES := ["SnapKeys", "SnapSplitKeys", "SnapSaveKeys"]
        static GROUP := Map("SnapKeys", 2, "SnapSplitKeys", 3, "SnapSaveKeys", 5)

        m := {rows: [], readOnly: false, why: "", lines: StrSplit(text, "`n"), tableCol: Map(), ok: true}
        static SINGLE := Map("modifier", {var: "SnapModifier", label: "Modifier, held with every key", group: 1},
            "picker", {var: "SnapPickerKey", label: "Open the layout picker", group: 4},
            "clipboard", {var: "ClipboardHistoryKey", label: "Open clipboard history", group: 6},
            "editor", {var: "ShortcutEditorKey", label: "Open this window", group: 7})
        singles := Map(), assigns := Map()
        starts := Map(), ends := Map(), binds := Map(), refs := Map(), badBind := Map()
        for t in TABLES
            starts[t] := [], binds[t] := [], refs[t] := [], badBind[t] := []
        for name in SINGLE
            singles[name] := [], assigns[name] := [], binds[name] := [], badBind[name] := []
        tbl := "", inBlock := false, tableRows := Map()
        for i, raw in m.lines {
            L := SubStr(raw, -1) = "`r" ? SubStr(raw, 1, -1) : raw
            if inBlock {
                if InStr(L, "*/")
                    inBlock := false
                continue
            }
            if RegExMatch(L, "^\s*/\*") {
                inBlock := !InStr(SubStr(L, InStr(L, "/*") + 2), "*/")
                continue
            }
            if tbl != "" {
                if RegExMatch(L, RX["end"]) {
                    ends[tbl] := i, tbl := ""
                    continue
                }
                if RegExMatch(L, RX["blank"])
                    continue
                if tbl = "SnapSaveKeys" && RegExMatch(L, RX["saverow"], &x) {
                    act := Trim(x[5], '"')
                    r := this._Row(tbl, tbl "/" act "/" x[7], (act = "save" ? "Save arrangement " : "Bring back arrangement ") x[7], i, x)
                } else if tbl != "SnapSaveKeys" && RegExMatch(L, RX["row"], &x) {
                    act := Trim(x[5], '"')
                    r := this._Row(tbl, tbl "/" act, this._LabelOf(tbl, act), i, x)
                } else {
                    r := {kind: "line", table: tbl, id: tbl "/line" i, label: Trim(L), line: i, off: 0, len: 0, fileKey: "", key: ""
                        , editable: false, why: "line " i " is written in a form the editor does not change", actCol: 0}
                }
                r.group := GROUP[tbl]
                m.rows.Push(r)
                if !tableRows.Has(tbl)
                    tableRows[tbl] := []
                tableRows[tbl].Push(r)
                continue
            }
            matched := false
            for name, spec in SINGLE {
                if RegExMatch(L, RX[name], &x) {
                    singles[name].Push(this._Row("", name, spec.label, i, x, name = "modifier" ? "modifier" : "key"))
                    matched := true
                    break
                }
            }
            if matched
                continue
            if RegExMatch(L, RX["start"], &x) {
                name := this._TableName(x[1])
                starts[name].Push(i)
                if starts[name].Length = 1
                    tbl := name
                else
                    refs[name].Push(i)
                continue
            }
            matched := false
            for name, pat in BIND_RX
                if RegExMatch(L, pat) {
                    binds[name].Push(i), matched := true
                    break
                }
            if matched
                continue
            code := RegExReplace(L, "(^|\s);.*$", "")
            if RegExMatch(code, "^\s*$")
                continue
            for t in TABLES
                if RegExMatch(code, "i)(?<![\w.])" t "(?!\w)")
                    (RegExMatch(code, "i)Bind\w*\(") ? badBind[t] : refs[t]).Push(i)
            for name, spec in SINGLE
                if RegExMatch(code, "i)^\s*" spec.var "\s*:=")
                    assigns[name].Push(i)
            if RegExMatch(code, "i)(?<![\w.])SnapPickerBind\(")
                badBind["picker"] := [i]
            if RegExMatch(code, "i)(?<![\w.])ClipboardHistory\.Start\(")
                badBind["clipboard"] := [i]
            if RegExMatch(code, "i)(?<![\w.])ShortcutEditorBind\(")
                badBind["editor"] := [i]
        }
        if tbl != ""
            ends[tbl] := 0                                                   ; never ends
        ; a table's rows are read-only when the table is not in the one form the editor can rewrite
        for t in TABLES {
            if !tableRows.Has(t) && !starts[t].Length
                continue
            why := ""
            if ends.Has(t) && ends[t] = 0
                why := t " never ends (from line " starts[t][1] ")"
            else if refs[t].Length
                why := t " is also changed on line " refs[t][1]
            else if badBind[t].Length
                why := t " is not bound with SnapModifier (line " badBind[t][1] ")"
            else if binds[t].Length != 1
                why := binds[t].Length ? t " is bound twice (line " binds[t][2] ")" : t " is not bound with SnapModifier"
            else if ends.Has(t) && binds[t][1] < ends[t]
                why := t " is bound before its rows (line " binds[t][1] ")"
            if why != "" && tableRows.Has(t)
                for r in tableRows[t]
                    if r.kind != "line"
                        r.editable := false, r.why := why
            ; the column where the actions of this table start (most rows; the largest on a tie)
            if tableRows.Has(t) {
                cnt := Map()
                for r in tableRows[t]
                    if r.kind = "key"
                        cnt[r.actCol] := (cnt.Has(r.actCol) ? cnt[r.actCol] : 0) + 1
                m.tableCol[t] := cnt
            }
        }
        ; individual settings
        mods := ""
        for name, spec in SINGLE {
            list := singles[name]
            if !list.Length && !assigns[name].Length
                continue
            r := list.Length ? list[1] : {kind: name = "modifier" ? "modifier" : "key", table: "", id: name, line: assigns[name][1], off: 0, len: 0
                , fileKey: "", key: "", editable: false, actCol: 0
                , label: spec.label}
            r.group := spec.group
            why := ""
            if list.Length > 1
                why := spec.var " is assigned twice (line " list[2].line ")"
            else if assigns[name].Length
                why := spec.var " is written in a form the editor does not know (line " assigns[name][1] ")"
            else if name != "modifier" && binds[name].Length != 1
                why := spec.var " is not bound with SnapModifier" (badBind[name].Length ? " (line " badBind[name][1] ")" : "")
            if why != ""
                r.editable := false, r.why := why
            if name = "modifier" {
                if why != "" || !list.Length
                    m.readOnly := true, m.why := (why != "" ? why : "SnapModifier is written in a form the editor does not know") "."
                mods := r.fileKey
            }
            m.rows.Push(r)
        }
        if !singles["modifier"].Length && !assigns["modifier"].Length
            m.readOnly := true, m.why := "SnapModifier was not found in hotkeys.ahk."
        ; order: by group, then by line
        sorted := []
        loop this.GroupNames.Length {
            gi := A_Index
            for r in m.rows
                if r.group = gi
                    sorted.Push(r)
        }
        m.rows := sorted
        ; ids: two rows with the same id get #2, #3; defaults
        seen := Map()
        for r in m.rows {
            if seen.Has(r.id)
                seen[r.id] += 1, r.id .= "#" seen[r.id]
            else
                seen[r.id] := 1
            r.hasDefault := r.kind != "line" && this.Defaults.Has(r.id)
            r.default := r.hasDefault ? this.Defaults[r.id] : ""
            if !r.HasOwnProp("why")
                r.why := ""
            if r.kind = "key" && r.editable {
                p := Shortcut.Parse(r.fileKey)
                if p.why = "unsupported"
                    r.editable := false, r.why := '"' r.fileKey '" is written in a form the editor does not change'
            }
        }
        if m.readOnly
            for r in m.rows
                r.editable := false
        return m
    }

    static _Row(tbl, id, label, i, x, kind := "key") {
        r := {kind: kind, table: tbl, id: id, label: label, line: i, off: x.Pos(2), len: x.Len(2), fileKey: x[2], key: x[2]
            , editable: true, why: "", actCol: 0}
        if tbl != ""
            r.actCol := x.Pos(5)
        return r
    }

    static _TableName(s) {
        for t in ["SnapKeys", "SnapSplitKeys", "SnapSaveKeys"]
            if s = t
                return t
        return s
    }

    static _LabelOf(tbl, act) {
        if tbl = "SnapKeys" {
            n := RegExReplace(act, "i)^Snap", "")
            if Snap.LayoutIndex.Has(n)
                return Snap.LayoutIndex[n].label
        } else if tbl = "SnapSplitKeys" {
            n := RegExReplace(act, "i)^SnapSplit", "")
            if SnapSplit.SplitIndex.Has(n)
                return SnapSplit.SplitIndex[n].label
        }
        return act
    }

    ; ---------------------------------------------------------------- the writer (section 4.8)

    ; The new text for a model with pending keys. Throws when the read-back check fails. Touches no file.
    static Write(model) {
        if model.readOnly
            throw Error("the list is read-only")
        lines := model.lines.Clone()
        changedLines := Map()
        for r in model.rows {
            if !this._IsChanged(r)
                continue
            raw := lines[r.line]
            cr := SubStr(raw, -1) = "`r"
            body := cr ? SubStr(raw, 1, -1) : raw
            lines[r.line] := this._EditLine(body, r, model) (cr ? "`r" : "")
            changedLines[r.line] := r
        }
        out := ""
        for i, L in lines
            out .= (i > 1 ? "`n" : "") L
        ; the read-back check
        m2 := this.Read(out)
        bad := ""
        if m2.rows.Length != model.rows.Length
            bad := "rows " m2.rows.Length " != " model.rows.Length
        else
            for i, r in model.rows {
                r2 := m2.rows[i]
                if r2.id != r.id
                    bad := "row " i " id " r2.id " != " r.id
                else if r.kind != "line" && r.editable && !(r2.fileKey == (changedLines.Has(r.line) ? r.key : r.fileKey))
                    bad := "row " r.id " reads " r2.fileKey " not " r.key
                if bad != ""
                    break
            }
        if bad = "" && m2.lines.Length != model.lines.Length
            bad := "line count"
        if bad = ""
            for i, L in m2.lines
                if !changedLines.Has(i) && !(L == model.lines[i]) {
                    bad := "line " i " changed"
                    break
                }
        if bad != "" {
            this._Log("apply", {step: "write", error: bad})
            throw Error("read-back: " bad)
        }
        return out
    }

    static _EditLine(body, r, model) {
        pre := SubStr(body, 1, r.off - 1)
        oldKey := SubStr(body, r.off, r.len)
        after := SubStr(body, r.off + r.len)                                     ; from the closing quote on
        nk := r.key
        if r.table != "" {
            if !RegExMatch(after, '^"(\s*,)([ \t]*)(.*)$', &a)
                return pre nk after
            if InStr(a[2], "`t")
                return pre nk after
            cnt := model.tableCol.Has(r.table) ? model.tableCol[r.table].Clone() : Map()
            if cnt.Has(r.actCol)
                cnt[r.actCol] -= 1
            best := 0, bestN := 0
            for col, n in cnt
                if n > bestN || n = bestN && n > 0 && col > best
                    best := col, bestN := n
            target := bestN > 0 ? best : r.actCol
            used := StrLen(pre) + StrLen(nk) + 1 + StrLen(a[1])                  ; characters before the white space
            ws := Max(1, target - 1 - used)
            return pre nk '"' a[1] this._Spaces(ws) a[3]
        }
        if RegExMatch(after, '^"([ \t]*)(;.*)$', &a) && !InStr(a[1], "`t") {
            ws := Max(1, StrLen(a[1]) + StrLen(oldKey) - StrLen(nk))
            return pre nk '"' this._Spaces(ws) a[2]
        }
        return pre nk after
    }

    static _Spaces(n) {
        s := ""
        loop n
            s .= " "
        return s
    }

    ; ---------------------------------------------------------------- findings (section 7)

    static PendingModifier(model := "") {
        model := model ? model : this.Model
        for r in model.rows
            if r.kind = "modifier"
                return r.key
        return this.Modifier
    }

    ; the row's full chord as a Hotkey() string, or "" (the modifier row, an unrecognised line)
    static ChordOf(r, pm) {
        if r.kind != "key" || r.key = ""
            return ""
        p := Shortcut.Parse(r.key)
        if p.why = "unsupported"
            return ""
        return Shortcut.Hotkey(pm, r.key)
    }

    static Findings(model) {
        static win := ""
        if !IsObject(win) {
            win := Map()
            for w in this.WindowsKeys {
                if InStr(w[1], "digit") {
                    loop 10
                        win[Shortcut.Id(StrReplace(w[1], "digit", A_Index - 1))] := w[2]
                } else
                    win[Shortcut.Id(w[1])] := w[2]
            }
        }
        pm := this.PendingModifier(model)
        ids := Map(), chord := Map()
        for i, r in model.rows {
            hk := this.ChordOf(r, pm)
            if hk = ""
                continue
            chord[i] := hk
            id := Shortcut.Id(hk)
            if !ids.Has(id)
                ids[id] := []
            ids[id].Push(i)
        }
        res := Map()
        for i, r in model.rows {
            list := []
            res[i] := list
            if r.kind = "modifier" {
                if Shortcut.SortMods(r.key) = "^#!+"
                    list.Push({id: "F6", kind: "warn", text: "Ctrl+Win+Alt+Shift is the Office key: pressing those four opens Copilot or an Office program."})
                continue
            }
            if !chord.Has(i) || !r.editable && r.kind != "key"
                continue
            if !r.editable
                continue
            hk := chord[i], X := Shortcut.Text(hk)
            p := Shortcut.Parse(r.key)
            if p.why = "unknown key"
                list.Push({id: "F4", kind: "block", text: 'AutoHotkey does not know the key "' p.key '"'})
            id := Shortcut.Id(hk)
            others := []
            for j in ids[id]
                if j != i
                    others.Push(j)
            if others.Length
                list.Push({id: "F1", kind: "block", text: "Also the shortcut of " model.rows[others[1]].label (others.Length > 1 ? " and " (others.Length - 1) " more" : "")})
            s := Shortcut.Split(hk), mods := Shortcut.SortMods(s.mods), kid := Shortcut.KeyId(s.key)
            if mods = "#" && kid = Shortcut.KeyId("l")
                list.Push({id: "F2", kind: "block", text: "Win+L always locks the PC. Windows does not let a program take it."})
            if InStr(mods, "^") && InStr(mods, "!") && (kid = Shortcut.KeyId("Delete") || kid = Shortcut.KeyId("NumpadDel"))
                list.Push({id: "F3", kind: "block", text: "Ctrl+Alt+Delete always opens Windows' security screen."})
            if win.Has(id) && !(r.id = "clipboard" && id = Shortcut.Id("#v"))
                list.Push({id: "F5", kind: "warn", text: "Windows uses " X ": " win[id] ". This shortcut would take its place."})
            if mods = "^#!+"
                list.Push({id: "F6", kind: "warn", text: "Ctrl+Win+Alt+Shift is the Office key: pressing those four opens Copilot or an Office program."})
            if !RegExMatch(mods, "[\^#!]")
                list.Push({id: "F7", kind: "warn", text: X " has no Ctrl, Win or Alt. " X " would stop working as a normal key in every program."})
            else if !InStr(mods, "#") && (InStr(mods, "^") ? !InStr(mods, "!") : InStr(mods, "!"))
                list.Push({id: "F8", kind: "warn", text: "Programs use Ctrl and Alt shortcuts themselves. " X " would no longer reach them."})
            if Shortcut.Keyboard.Has(id)
                list.Push({id: "F9", kind: "warn", text: X " is " this._KeyFrom(Shortcut.Keyboard[id].action, &k)
                    . "). hotkeys.ahk would take it and that " k " would stop working."})
            else if Shortcut.KeyboardSkipped.Has(id)            ; hotkeys.ahk took it at start: that row was skipped
                list.Push({id: "F9", kind: "warn", text: X " is " this._KeyFrom(Shortcut.KeyboardSkipped[id].action, &k)
                    . "). hotkeys.ahk has taken it, so that " k " does nothing."})
        }
        return res
    }

    ; "a keyboard key in keyboard-keys.ahk (Top Left Quarter" or "a script key in script-keys.ahk (Update" for a row
    ; Shortcut.RegisterKeyboard took: script-keys.ahk's actions are Script_<Name>; kind = "keyboard key" / "script key"
    static _KeyFrom(action, &kind) {
        if SubStr(action, 1, 7) = "Script_" {
            kind := "script key"
            return "a script key in script-keys.ahk (" SubStr(action, 8)
        }
        kind := "keyboard key"
        return "a keyboard key in keyboard-keys.ahk (" Shortcut.ActionText(action)
    }

    ; ---------------------------------------------------------------- Apply (section 8)

    ; Returns the step it ended at: "nothing", "readonly", "blocked", "changed", "write", "backup", "save",
    ; "validate", "restart".
    static Apply() {
        if this.Model.readOnly
            return "readonly"
        if this._HasBlock()
            return "blocked"
        n := this._ChangedCount()
        if !n && !this._stale
            return "nothing"
        T := Win32.QPC(), steps := ""
        Step(name) => (steps .= name "=" Round(Win32.QPC() - T, 1) " ")
        path := this.File
        ; 1. read again
        now := this._ReadBytes(path)
        if !IsObject(now) || !this._SameBytes(now, this._modelBytes) {
            this._Reload8_5()
            this._Log("apply", {step: "changed", ms: Round(Win32.QPC() - T, 1)})
            return "changed"
        }
        Step("read")
        wrote := false
        if n {
            ; 2. build and check
            try
                newText := this.Write(this.Model)
            catch as e {
                this._SetBanner("Internal error: the new file did not read back as intended. Nothing was written.", "danger")
                return "write"
            }
            Step("build")
            ; 3. back up
            try
                this._Backup(path)
            catch as e {
                this._SetBanner("Could not write hotkeys.ahk.bak (" this._ErrText(e) "). Nothing was changed.", "danger")
                this._Log("apply", {step: "backup", error: e.Message})
                return "backup"
            }
            Step("backup")
            ; 4. write: a temporary file, then moved over the old one
            try {
                bytes := this._Encode(newText)
                f := FileOpen(path ".tmp", "w", "UTF-8-RAW")
                f.RawWrite(bytes, bytes.Size)
                f.Close()
                if !DllCall("MoveFileExW", "str", path ".tmp", "str", path, "uint", 0x1 | 0x8)   ; REPLACE_EXISTING | WRITE_THROUGH
                    throw OSError(A_LastError)
            } catch as e {
                try FileDelete(path ".tmp")
                this._SetBanner("Could not write hotkeys.ahk (" this._ErrText(e) "). Nothing was changed.", "danger")
                this._Log("apply", {step: "save", error: e.Message})
                return "save"
            }
            wrote := true
            Step("write")
        }
        ; 5. validate
        if this.Validate {
            v := this._RunValidate()
            Step("validate")
            if v.code != 0 {
                err := wrote ? this._PutBack(path) : ""
                if err = ""                     ; else the list still matches the old bytes: the next Apply reads the file again (8.5)
                    this._modelBytes := this._ReadBytes(path)
                ; the error can be in another file of the script (a mistake in keyboard-keys.ahk): name that file
                other := v.file != "" && v.file != "hotkeys.ahk" ? v.file : ""
                this._SetBanner(!wrote ? "AutoHotkey does not accept " (other != "" ? other : "hotkeys.ahk") ": " v.line ". The script was not restarted."
                    : err = "" ? (other != "" ? "AutoHotkey does not accept " other ", so hotkeys.ahk was put back as it was: "
                        : "AutoHotkey does not accept the new hotkeys.ahk, so it was put back as it was: ") v.line
                    : this._PutBackFailed("AutoHotkey does not accept " (other != "" ? other : "the new hotkeys.ahk") " (" v.line ")", err), "danger")
                this._Log("rollback", {by: "validate", why: v.line, putBack: wrote ? (err = "" ? "ok" : err) : "nothing written"})
                this._Log("apply", {step: "validate", code: v.code, stderr: v.line, steps: RTrim(steps)})
                return "validate"
            }
        }
        ; 6. mark, 7. restart
        b := this._ReadBytes(path)
        this._Marker(path, "kind=applied`ntime=" A_Now "`nchanged=" n "`nsize=" b.Size "`ncrc=" this._Crc(b))
        Step("mark")
        this.State := "applying"
        this.Summary := "Restarting..."
        this._Redraw()
        this._wrote := wrote
        this._Log("apply", {step: "restart", changed: n, steps: RTrim(steps), ms: Round(Win32.QPC() - T, 1)})
        this._reloadT := Win32.QPC()
        SetTimer(this._aliveTimer, -3000)
        Reload()
        return "restart"
    }

    static _wrote := false, _stale := false

    ; 8.2: three seconds after the restart was asked for, this instance is still alive: the new one did not
    ; load (AutoHotkey shows its own error box), or it is still loading (a slow disk, a virus scanner). While
    ; the instance Reload() started runs and shows no window, wait (every 0.5 s, at most 30 s in all): it
    ; replaces this one when it has loaded. Otherwise put the backup back.
    static _StillAlive() {
        waited := Win32.QPC() - this._reloadT
        if waited < 30000 && this._NewInstanceLoading() {
            SetTimer(this._aliveTimer, -500)
            return
        }
        path := this.File
        try FileDelete(path ".applied")
        err := this._wrote ? this._PutBack(path) : ""
        if err = ""
            this._modelBytes := this._ReadBytes(path)
        this.State := "list"
        this._SetBanner(!this._wrote ? "The script did not restart."
            : err = "" ? "The script did not restart, so hotkeys.ahk was put back as it was."
            : this._PutBackFailed("The script did not restart", err), "danger")
        this._Log("rollback", {by: "old", why: "still alive " Round(waited / 1000, 1) " s after the restart", putBack: this._wrote ? (err = "" ? "ok" : err) : "nothing written"})
    }

    static _reloadT := 0

    ; A child process of this one running AutoHotkey that has no visible window: the new instance, loading.
    ; With its error box up (it did not load) it has a visible window; gone, it is not loading either.
    static _NewInstanceLoading() {
        SplitPath(A_AhkPath, &exe)
        me := ProcessExist()
        snap := DllCall("CreateToolhelp32Snapshot", "uint", 2, "uint", 0, "ptr")        ; TH32CS_SNAPPROCESS
        if snap = -1 || !snap
            return false
        ; PROCESSENTRY32W: th32ProcessID at 8, th32ParentProcessID and szExeFile after the pointer-sized heap id
        sz := A_PtrSize = 8 ? 568 : 556, offParent := A_PtrSize = 8 ? 32 : 24, offExe := A_PtrSize = 8 ? 44 : 36
        pe := Buffer(sz, 0), NumPut("uint", sz, pe)
        kids := []
        if DllCall("Process32FirstW", "ptr", snap, "ptr", pe)
            loop {
                if NumGet(pe, offParent, "uint") = me && StrGet(pe.Ptr + offExe, 260, "UTF-16") = exe
                    kids.Push(NumGet(pe, 8, "uint"))
            } until !DllCall("Process32NextW", "ptr", snap, "ptr", pe)
        DllCall("CloseHandle", "ptr", snap)
        dhw := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        loading := false
        for pid in kids
            if ProcessExist(pid) && !WinExist("ahk_pid " pid)
                loading := true
        DetectHiddenWindows(dhw)
        return loading
    }

    ; /Validate through cmd, stderr to a file, hidden, at most 5 s: {code, line, file}; file = the name of the
    ; file AutoHotkey's first error is in ("hotkeys.ahk", "keyboard-keys.ahk"), "" when the line names none
    ; /Validate of the script: {code, line, file}; code -2 = it took more than 5 s. Through a wrapper that sends
    ; load-time warnings to stdout: by default each is a message box, even under /Validate, so the check would
    ; hang on it and leave the box open, and the restarted script would show it. A warning fails the check like
    ; an error (as lib\update.ahk _Validate does).
    static _RunValidate() {
        err := A_Temp "\ahk-gordon-validate-" ProcessExist() ".txt"
        wrap := A_Temp "\ahk-gordon-validate-" ProcessExist() ".ahk"
        SplitPath(A_ScriptFullPath, &scriptName)
        try FileDelete(err)
        try FileDelete(wrap)
        try FileAppend("#Warn VarUnset, StdOut`n#Warn Unreachable, StdOut`n#Include " A_ScriptDir "\`n#Include " scriptName "`n", wrap, "UTF-8")
        catch as e
            return {code: 1, line: "could not write " wrap " (" e.Message ")", file: ""}
        cmd := A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut=UTF-8 /Validate "' wrap '" > "' err '" 2>&1"'
        code := -1
        try {
            Run(cmd, , "Hide", &pid)
            h := DllCall("OpenProcess", "uint", 0x101000, "int", 0, "uint", pid, "ptr")      ; SYNCHRONIZE | QUERY_LIMITED_INFORMATION
            if h {
                if DllCall("WaitForSingleObject", "ptr", h, "uint", 5000, "uint") = 0
                    DllCall("GetExitCodeProcess", "ptr", h, "uint*", &code)
                else {
                    code := -2                     ; cmd and the AutoHotkey it started: the whole tree
                    try RunWait(A_ComSpec " /c taskkill /T /F /PID " pid, , "Hide")
                }
                DllCall("CloseHandle", "ptr", h)
            } else {
                ProcessWaitClose(pid, 5)
                code := FileExist(err) && FileGetSize(err) > 0 ? 2 : 0
            }
        }
        try FileDelete(wrap)
        line := "", txt := ""
        try txt := FileRead(err, "UTF-8")
        if code = 0 && InStr(txt, "==>")           ; a warning: AutoHotkey still exits 0
            code := 1
        lines := StrSplit(txt, "`n", "`r")
        for i, ln in lines
            if InStr(ln, "==>") || line = "" && Trim(ln) != "" {
                line := Trim(ln)
                if InStr(ln, "==>") {
                    if i < lines.Length && InStr(lines[i + 1], "Specifically:")      ; the name the warning is about
                        line .= " " Trim(lines[i + 1])
                    break
                }
            }
        try FileDelete(err)
        ; "C:\x\hotkeys.ahk (23) : ==> Missing """  ->  "hotkeys.ahk (23): Missing """"
        fname := ""
        if RegExMatch(line, "^(.*?)\s*\((\d+)\)\s*:\s*==>\s*(.*)$", &m) {
            SplitPath(m[1], &fname)
            line := fname " (" m[2] "): " m[3]
        }
        if code = -2
            line := "the check took more than 5 s", fname := ""
        return {code: code, line: line, file: fname}
    }

    ; 8.5: the file changed while the window was open. Read it again, keep what still fits.
    static _Reload8_5() {
        oldModel := this.Model
        pend := Map()
        for r in oldModel.rows
            if r.editable && r.key !== r.fileKey
                pend[r.id] := {from: r.fileKey, to: r.key}
        ; the current row, the last row and the row under the pointer are indexes into the old list: keep them by id
        IdOf(ref) {
            if SubStr(ref, 1, 4) != "row:"
                return ""
            i := Integer(SubStr(ref, 5))
            return i >= 1 && i <= oldModel.rows.Length ? oldModel.rows[i].id : ""
        }
        curId := IdOf(this.Cur), lastId := IdOf(this._lastRow)
        this._Load(true)
        RefOf(id) {
            if id != ""
                for i, r in this.Model.rows
                    if r.id = id
                        return "row:" i
            return this._FirstRow() ? "row:" this._FirstRow() : ""
        }
        if SubStr(this.Cur, 1, 4) = "row:"
            this.Cur := RefOf(curId) != "" ? RefOf(curId) : "btn:cancel"
        if SubStr(this._lastRow, 1, 4) = "row:"
            this._lastRow := RefOf(lastId)
        this._hover := "", this._pressed := ""
        this._ClampScroll()
        kept := 0, dropped := 0
        for id, p in pend {
            ok := false
            for r in this.Model.rows
                if r.id = id && r.editable && r.fileKey == p.from
                    r.key := p.to, ok := true
            ok ? kept++ : dropped++
        }
        this._Recompute()
        this._LogModel()
        this._SetBanner("hotkeys.ahk was changed by another program. Nothing was saved."
            . (dropped ? " " dropped " of your changes no longer fit and were dropped." : " Look at the list again, then press Apply."), "warn")
    }

    ; ================================================================ capture (section 6)

    static Capture(ri) {
        r := this.Model.rows[ri]
        if !r.editable || this._cap
            return false
        this._cap := {row: ri, kind: r.kind = "modifier" ? "mod" : "chord", t0: A_TickCount, held: Map(), most: "", done: false
            , msg: "", msgKind: "", big: "...", cand: "", ih: 0, wasSuspended: A_IsSuspended, last: A_TickCount}
        try TraySetIcon(, , true)
        Suspend(true)
        this.State := "wait"
        this.Cur := "row:" ri
        this._Redraw()
        this._Log("capture", {row: r.id, kind: this._cap.kind})
        SetTimer(this._waitTimer, 15)
        this._WaitTick()
        return true
    }

    static _KeysDown() {
        s := ""
        loop 254
            if A_Index >= 8 && (DllCall("GetAsyncKeyState", "int", A_Index, "short") & 0x8000)
                s .= (s = "" ? "" : ", ") GetKeyName(Format("vk{:02X}", A_Index))
        return s
    }

    static _WaitTick() {
        c := this._cap
        if !c || this.State != "wait"
            return SetTimer(this._waitTimer, 0)
        keys := this._KeysDown()
        if keys != "" && A_TickCount - c.t0 < 3000
            return
        SetTimer(this._waitTimer, 0)
        if keys != "" {
            this._EndCapture("held")
            this._SetFlash("A key is held down (" keys "). Let go and try again.", "danger")
            return
        }
        ih := InputHook("L0")
        ih.KeyOpt("{All}", "NS")                                    ; every key: tell the script, give it to nobody else
        ih.OnKeyDown := ObjBindMethod(this, "_HookDown")
        ih.OnKeyUp := ObjBindMethod(this, "_HookUp")
        c.ih := ih
        ih.Start()
        c.last := A_TickCount
        this.State := "listen"
        SetTimer(this._idleTimer, 250)
        SetTimer(this._fgTimer, 100)
        this._Log("listen", {waitMs: A_TickCount - c.t0})
        this._Redraw()
    }

    static _HookDown(ih, vk, sc) {
        Critical(1000)
        c := this._cap
        if !c || c.ih != ih
            return
        c.last := A_TickCount
        name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))
        if name = ""
            name := Format("vk{:02X}", vk)
        fresh := !c.held.Has(vk)
        c.held[vk] := name
        this._Log("key", {dir: "down", name: name, rep: fresh ? 0 : 1})
        if this.State = "drain" || !fresh
            return
        isMod := Shortcut.ModChar(name) != ""
        held := []
        for k, n in c.held
            if k != vk
                held.Push(n)
        mods := Shortcut.Mods(held)
        if isMod {
            ; in confirm the card keeps the chord it asks about until a new one is complete; the modifier
            ; row's new one is complete when its keys are let go (_HookUp)
            if this.State = "confirm" && c.kind != "mod"
                return
            all := Shortcut.Mods(this._HeldNames())
            if c.kind = "mod" && StrLen(all) >= StrLen(c.most)
                c.most := all
            c.big := Shortcut.ModText(all) "..."
            this._Redraw()
            return
        }
        if (name = "Escape") && mods = "" {
            this._Cancel()
            return
        }
        if this.State = "confirm" && (name = "Enter" || name = "NumpadEnter") && mods = "" {
            this._Accept(c.cand)
            return
        }
        if c.kind = "mod" {
            c.msg := "Only Ctrl, Win, Alt and Shift here", c.msgKind := "danger"
            this._Redraw()
            return
        }
        this._Judge(mods, Shortcut.WriteName(name, vk))
    }

    static _HookUp(ih, vk, sc) {
        Critical(1000)
        c := this._cap
        if !c || c.ih != ih
            return
        c.last := A_TickCount
        name := c.held.Has(vk) ? c.held[vk] : GetKeyName(Format("vk{:X}sc{:X}", vk, sc))
        if c.held.Has(vk)
            c.held.Delete(vk)
        this._Log("key", {dir: "up", name: name})
        if c.kind = "mod" && (this.State = "listen" || this.State = "confirm") && Shortcut.ModChar(name) != "" && c.most != "" {
            most := c.most
            c.most := ""
            if !RegExMatch(most, "[\^#!]") {
                c.msg := "Needs Ctrl, Win or Alt", c.msgKind := "danger", c.big := "..."
                this._Redraw()
            } else
                this._JudgeMod(most)
        } else if this.State = "listen" || this.State = "confirm" {
            if c.held.Count = 0 && this.State = "listen" && c.cand = ""
                c.big := "..."
            else if this.State = "listen" && c.cand = "" {
                all := Shortcut.Mods(this._HeldNames())
                c.big := all = "" ? "..." : Shortcut.ModText(all) "..."
            }
            this._Redraw()
        }
        if this.State = "drain" && c.held.Count = 0
            this._EndCapture("done")
    }

    static _HeldNames() {
        out := []
        for k, n in this._cap.held
            out.Push(n)
        return out
    }

    ; a complete chord: refuse (a block), ask (a warning, a duplicate) or take it
    static _Judge(mods, key) {
        c := this._cap, r := this.Model.rows[c.row]
        pm := this.PendingModifier()
        ks := Shortcut.ForChord(mods, key, pm)
        hk := Shortcut.Hotkey(pm, ks)
        c.big := Shortcut.ModText(Shortcut.Split(hk).mods) Shortcut.KeyText(Shortcut.Split(hk).key)
        cur := this.ChordOf(r, pm)
        this._Log("chord", {row: r.id, hotkey: hk, key: ks})
        if cur != "" && Shortcut.Id(cur) = Shortcut.Id(hk) && Shortcut.Parse(r.key).ok {
            this._Log("outcome", {row: r.id, outcome: "same"})
            c.cand := "", this.State := "drain"
            this._Redraw()
            this._MaybeDrained()
            return
        }
        old := r.key
        r.key := ks
        f := this.Findings(this.Model)[c.row]
        r.key := old
        blocks := [], warns := [], dup := ""
        for x in f
            if x.id = "F1"
                dup := x
            else if x.kind = "block"
                blocks.Push(x.text)
            else
                warns.Push(x.text)
        if blocks.Length {
            c.msg := blocks[1], c.msgKind := "danger", c.cand := "", this.State := "listen"
            this._Log("outcome", {row: r.id, hotkey: hk, outcome: "refused", why: blocks[1]})
            this._Redraw()
            return
        }
        if dup != "" || warns.Length {
            msg := ""
            if dup != "" {
                other := RegExReplace(dup.text, "^Also the shortcut of ", "")
                msg := other " uses " Shortcut.Text(hk) ". Both rows will be marked until one of them has another key."
            }
            for w in warns
                msg .= (msg = "" ? "" : " ") w
            c.msg := msg, c.msgKind := dup != "" ? "danger" : "warn", c.cand := ks, this.State := "confirm"
            this.Cur := "btn:use"
            this._Log("outcome", {row: r.id, hotkey: hk, outcome: "confirm", why: msg})
            this._Redraw()
            return
        }
        this._Accept(ks)
    }

    static _JudgeMod(most) {
        c := this._cap
        c.big := RTrim(Shortcut.ModText(most), "+")
        if most = "^#!+" {
            c.msg := "Ctrl+Win+Alt+Shift is the Office key: pressing those four opens Copilot or an Office program."
            c.msgKind := "warn", c.cand := most, this.State := "confirm", this.Cur := "btn:use"
            this._Redraw()
            return
        }
        this._Accept(most)
    }

    static _Accept(ks) {
        c := this._cap, r := this.Model.rows[c.row]
        from := r.key
        r.key := ks
        c.cand := "", c.msg := "", this.State := "drain"
        this._Recompute()
        this.Cur := "row:" c.row, this.CurBy := "keys"
        this._Log("set", {row: r.id, from: from, to: ks, by: "capture"})
        this._Log("outcome", {row: r.id, outcome: "accepted", key: ks})
        this._Redraw()
        this._LogModel()
        this._MaybeDrained()
    }

    static _Cancel() {
        c := this._cap
        if !c
            return
        this._Log("outcome", {row: this.Model.rows[c.row].id, outcome: "cancelled"})
        this.State := "drain", c.cand := ""
        this.Cur := "row:" c.row
        this._Redraw()
        this._MaybeDrained()
    }

    static _MaybeDrained() {
        c := this._cap
        if !c
            return
        if !c.ih || c.held.Count = 0
            this._EndCapture("done")
        else
            SetTimer(this._drainTimer, 50)
    }

    static _DrainTick() {
        c := this._cap
        if !c || this.State != "drain"
            return SetTimer(this._drainTimer, 0)
        if c.held.Count = 0 || A_TickCount - c.last > 1500
            this._EndCapture(c.held.Count ? "drain-timeout" : "done")
    }

    static _IdleTick() {
        c := this._cap
        if !c
            return SetTimer(this._idleTimer, 0)
        if (this.State = "listen" || this.State = "confirm") && A_TickCount - c.last > this.CaptureIdleMs
            this._EndCapture("idle")
    }

    static _FgTick() {
        if !this._cap
            return SetTimer(this._fgTimer, 0)
        if DllCall("GetForegroundWindow", "ptr") != this.Hwnd
            this._EndCapture("focus")
    }

    ; every way out of a capture: hook off, Suspend and the tray icon as they were
    static _EndCapture(why) {
        c := this._cap
        if !c
            return
        this._cap := ""
        for t in [this._waitTimer, this._idleTimer, this._fgTimer, this._drainTimer]
            SetTimer(t, 0)
        if c.ih
            try c.ih.Stop()
        Suspend(c.wasSuspended ? true : false)
        try TraySetIcon(, , false)
        if this.State != "question" && this.State != "applying"
            this.State := "list"
        this.Cur := "row:" c.row
        this._Log("captureEnd", {why: why, suspended: A_IsSuspended})
        if this.IsOpen
            this._Redraw()
    }

    ; ================================================================ window

    static _Init() {
        this._inited := true
        old := Win32.EnterPhysical()
        try {
            this._gui := Gui("-MinimizeBox -MaximizeBox -DPIScale", "Edit shortcuts")
            this._gui.BackColor := "F3F3F3"
            this._gui.OnEvent("Close", (*) => (ShortcutEditor._RequestClose("button"), true))
            this.Hwnd := this._gui.Hwnd
            Snap.Exclude[this.Hwnd] := "editor"
            DllCall("imm32\ImmAssociateContextEx", "ptr", this.Hwnd, "ptr", 0, "uint", 0)
            hdc := DllCall("GetDC", "ptr", 0, "ptr")
            this._dc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
            DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
            this._fontOld := DllCall("GetCurrentObject", "ptr", this._dc, "uint", 6, "ptr")
            DllCall("SetBkMode", "ptr", this._dc, "int", 1)
            this._rc := Buffer(16, 0)
            DllCall("wtsapi32\WTSRegisterSessionNotification", "ptr", this.Hwnd, "uint", 0)
        } finally
            Win32.LeavePhysical(old)
        for msg, fn in Map(0x000F, "_OnPaint", 0x0014, "_OnErase", 0x0200, "_OnMouseMove", 0x02A3, "_OnMouseLeave"
            , 0x0201, "_OnLButtonDown", 0x0203, "_OnLButtonDown", 0x0202, "_OnLButtonUp", 0x0100, "_OnKeyDown"
            , 0x0104, "_OnSysKeyDown", 0x0112, "_OnSysCommand", 0x0006, "_OnActivate", 0x02E0, "_OnDpiChanged"
            , 0x007E, "_OnDisplayChange", 0x020A, "_OnWheel", 0x02B1, "_OnSession", 0x0215, "_OnCaptureChanged")
            OnMessage(msg, ObjBindMethod(ShortcutEditor, fn))
        this._waitTimer := ObjBindMethod(ShortcutEditor, "_WaitTick")
        this._idleTimer := ObjBindMethod(ShortcutEditor, "_IdleTick")
        this._fgTimer := ObjBindMethod(ShortcutEditor, "_FgTick")
        this._drainTimer := ObjBindMethod(ShortcutEditor, "_DrainTick")
        this._aliveTimer := ObjBindMethod(ShortcutEditor, "_StillAlive")
        OnExit(ObjBindMethod(ShortcutEditor, "_OnExit"))
    }

    static _Palette(theme) {
        P := {}
        for k, v in SnapPicker.Palettes[theme].OwnProps()
            P.%k% := v
        for k, v in this.Extra[theme].OwnProps()
            P.%k% := v
        return P
    }

    static _Dwm() {
        P := this._pal
        Win32.DwmSetInt(this.Hwnd, 20, this._theme = "dark" ? 1 : 0)
        Win32.DwmSetInt(this.Hwnd, 35, SnapPicker._Bgr(P.panelBg))
        Win32.DwmSetInt(this.Hwnd, 34, SnapPicker._Bgr(P.panelBorder))
    }

    static _Foreground() {
        DllCall("SetForegroundWindow", "ptr", this.Hwnd)
        if DllCall("GetForegroundWindow", "ptr") != this.Hwnd {
            SetWinDelay(-1)
            try WinActivate(this.Hwnd)
        }
    }

    ; the file, the model, the findings; the start-snapshot and cross checks (4.5, 4.6, 8.6)
    static _Load(keepBanner := false) {
        if !keepBanner
            this.Banner := "", this.BannerKind := ""
        this._flash := ""
        bytes := this._ReadBytes(this.File)
        this._modelBytes := bytes
        if !IsObject(bytes) {
            this.Model := {rows: [], readOnly: true, why: "hotkeys.ahk was not found.", lines: [], tableCol: Map(), ok: false}
        } else {
            text := this._Decode(bytes)
            enc := this._Encode(text)
            this.Model := this.Read(text)
            if !this._SameBytes(enc, bytes) {
                this.Model.readOnly := true, this.Model.why := "hotkeys.ahk is not UTF-8 text."
                for r in this.Model.rows
                    r.editable := false
            }
        }
        if A_IsCompiled
            this._AllReadOnly("The script is compiled: its shortcuts cannot be changed here.")
        this._stale := IsObject(bytes) && IsObject(this.Snapshot) && !this._SameBytes(bytes, this.Snapshot)
        if !this.Model.readOnly {
            ; the cross-check: the start snapshot read the same way must give the shortcuts AutoHotkey bound
            snap := IsObject(this.Snapshot) ? this.Read(this._Decode(this.Snapshot)) : this.Model
            diff := this._CrossCheck(snap)
            if diff.n
                this._AllReadOnly("The editor reads hotkeys.ahk differently from AutoHotkey (" diff.n " shortcut" (diff.n = 1 ? "" : "s") " differ). Edit the file by hand.")
                , this._Log("crosscheck", {differ: diff.n, which: diff.which})
        }
        if this.Model.readOnly && this.Model.why != ""
            this.Banner := this.Model.why, this.BannerKind := "danger"
        else if this._stale && this.Banner = ""
            this.Banner := "hotkeys.ahk was changed after the script started. Apply restarts the script with the file as it is.", this.BannerKind := "warn"
        this.Items := []
        last := 0
        for i, r in this.Model.rows {
            if r.group != last
                this.Items.Push({kind: "group", name: this.GroupNames[r.group]}), last := r.group
            this.Items.Push({kind: "row", r: i})
        }
        this._Recompute()
    }

    static _AllReadOnly(why) {
        this.Model.readOnly := true, this.Model.why := why
        for r in this.Model.rows
            r.editable := false
    }

    static _CrossCheck(model) {
        pm := ""
        for r in model.rows
            if r.kind = "modifier"
                pm := r.fileKey
        mine := Map(), unknown := 0
        for r in model.rows {
            if r.kind = "line" {
                unknown++
                continue
            }
            if r.kind != "key"
                continue
            p := Shortcut.Parse(r.fileKey)
            if p.why = "unsupported" {
                unknown++
                continue
            }
            id := Shortcut.Id(Shortcut.Hotkey(pm, r.fileKey))
            mine[id] := (mine.Has(id) ? mine[id] : 0) + 1
        }
        bound := Map()
        for hk in Shortcut.Bound {
            id := Shortcut.Id(hk)
            bound[id] := (bound.Has(id) ? bound[id] : 0) + 1
        }
        n := 0, which := "", extra := 0
        for id, k in mine
            if !bound.Has(id)
                n++, which .= id " "
        for id, k in bound
            if !mine.Has(id)
                extra++, which .= "+" id " "
        n += Max(0, extra - unknown)
        return {n: n, which: Trim(which)}
    }

    static _Recompute() {
        this.Found := this.Findings(this.Model)
    }

    static _FirstRow() {
        for it in this.Items
            if it.kind = "row"
                return it.r
        return 0
    }

    static _ChangedCount() {
        n := 0
        if !IsObject(this.Model)
            return 0
        for r in this.Model.rows
            if r.editable && (r.kind = "modifier" ? r.key !== r.fileKey : r.key != r.fileKey)
                n++
        return n
    }

    static _IsChanged(r) => r.editable && (r.kind = "modifier" ? r.key !== r.fileKey : r.key != r.fileKey)

    static _HasBlock() {
        for i, list in this.Found
            for x in list
                if x.kind = "block"
                    return true
        return false
    }

    ; {word, color} of a row's state word (3.1)
    static _StateWord(i) {
        r := this.Model.rows[i], P := this._pal
        f := this.Found.Has(i) ? this.Found[i] : []
        for x in f
            if x.id = "F1"
                return {word: "duplicate", color: P.danger}
        for x in f
            if x.kind = "block"
                return {word: "not possible", color: P.danger}
        if f.Length
            return {word: "warning", color: P.warn}
        if this._IsChanged(r)
            return {word: "changed", color: P.accent}
        if !r.editable
            return {word: "read-only", color: P.text2}
        return {word: "", color: P.text2}
    }

    static _ApplyEnabled() => this.IsOpen && this.State = "list" && !this.Model.readOnly && !this._HasBlock()
        && (this._ChangedCount() || this._stale)

    static _ResetEnabled() => this.State = "list" && !this.Model.readOnly

    ; ---------------------------------------------------------------- geometry (section 3.6)

    static Geometry(dpi, lines := 14) {
        D := this.DIP
        Z(n) => Max(1, Round(n * dpi / 96))
        g := {dpi: dpi, Z: Z, lines: lines}
        pad := Z(D.PAD), ln := Z(D.LINE), lh := Z(D.LINE_H)
        g.pad := pad, g.line := ln, g.lineH := lh, g.ring := Z(D.RING)
        g.w := 2 * pad + Z(D.LIST_W)
        y := pad
        g.intro := Win32.LTRB(pad, y, g.w - pad, y + Z(D.INTRO_H))
        y += Z(D.INTRO_H) + Z(D.INTRO_GAP)
        g.list := Win32.LTRB(pad, y, pad + Z(D.LIST_W), y + 2 * ln + lines * lh)
        g.inner := Win32.LTRB(g.list.l + ln, g.list.t + ln, g.list.r - ln, g.list.b - ln)
        y := g.list.b + Z(D.FOOT_GAP)
        g.div := Win32.LTRB(pad, y, g.w - pad, y + ln)
        y += ln + Z(D.FOOT_PAD)
        g.detail := Win32.LTRB(pad, y, g.w - pad, y + Z(D.TEXT_H))
        y += Z(D.TEXT_H)
        g.hint := Win32.LTRB(pad, y, g.w - pad, y + Z(D.TEXT_H))
        y += Z(D.TEXT_H) + Z(D.BTN_GAP_TOP)
        g.btnTop := y, g.btnH := Z(D.BTN_H)
        y += Z(D.BTN_H) + Z(D.PAD_BOTTOM)
        g.h := y
        I := g.inner
        g.sb := Win32.LTRB(I.r - Z(D.SB_AREA), I.t, I.r, I.b)
        g.colGroup := I.l + Z(D.COL_GROUP), g.colLabel := I.l + Z(D.COL_LABEL), g.colKeys := I.l + Z(D.COL_KEYS)
        g.stateR := g.sb.l - Z(D.STATE_GAP), g.stateL := g.stateR - Z(D.STATE_W)
        g.barW := Z(D.BAR_W)
        cw := g.list.w, ch := Z(D.CARD_H)                               ; as wide as the list: no row shows beside it
        cx := g.list.l + (g.list.w - cw) // 2, cy := g.list.t + (g.list.h - ch) // 2
        g.card := Win32.LTRB(cx, cy, cx + cw, cy + ch)
        cp := Z(D.CARD_PAD), y := cy + cp
        g.cLabel := Win32.LTRB(cx + cp, y, cx + cw - cp, y + Z(D.TEXT_H)), y += Z(D.TEXT_H)
        g.cTitle := Win32.LTRB(cx + cp, y, cx + cw - cp, y + Z(24)), y += Z(24) + Z(8)
        g.cBig := Win32.LTRB(cx + cp, y, cx + cw - cp, y + Z(40)), y += Z(40) + Z(4)
        g.cNow := Win32.LTRB(cx + cp, y, cx + cw - cp, y + Z(D.TEXT_H)), y += Z(D.TEXT_H) + Z(6)
        g.cMsg := Win32.LTRB(cx + cp, y, cx + cw - cp, y + 2 * Z(18)), y += 2 * Z(18) + Z(10)
        g.cBtnTop := y
        return g
    }

    ; fonts, geometry and the bitmap for a DPI (LIST_LINES drops by whole lines until the window fits)
    static _Prepare(dpi, work := "") {
        lines := this.DIP.LIST_LINES
        if IsObject(work) {
            loop {
                g := this.Geometry(dpi, lines)
                sz := this._OuterSizeFor(g, dpi)
                if sz.h + g.Z.Call(16) <= work.h || lines <= 6
                    break
                lines--
            }
        }
        this._geo := this.Geometry(dpi, lines)
        if this._fontDpi != dpi {
            DllCall("SelectObject", "ptr", this._dc, "ptr", this._fontOld, "ptr")
            if IsObject(this._f)
                for k in ["body", "bold", "title", "big"]
                    DllCall("DeleteObject", "ptr", this._f.%k%)
            Z := this._geo.Z, D := this.DIP
            this._f := {body: SnapPicker._Font(-Z(D.BODY), 400), bold: SnapPicker._Font(-Z(D.BODY), 600)
                , title: SnapPicker._Font(-Z(D.TITLE), 600), big: SnapPicker._Font(-Z(D.BIG), 600)}
            this._fontDpi := dpi
        }
        g := this._geo
        if this._bmpW != g.w || this._bmpH != g.h {
            hdc := DllCall("GetDC", "ptr", 0, "ptr")
            bmp := DllCall("CreateCompatibleBitmap", "ptr", hdc, "int", g.w, "int", g.h, "ptr")
            DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
            prev := DllCall("SelectObject", "ptr", this._dc, "ptr", bmp, "ptr")
            if this._bmp
                DllCall("DeleteObject", "ptr", this._bmp)
            else
                this._bmpOld := prev
            this._bmp := bmp, this._bmpW := g.w, this._bmpH := g.h
        }
        this._LayoutButtons()
    }

    static _OuterSize(dpi) => this._OuterSizeFor(this._geo, dpi)

    static _OuterSizeFor(g, dpi) {
        rc := Buffer(16, 0)
        NumPut("int", 0, "int", 0, "int", g.w, "int", g.h, rc)
        st := this.Hwnd ? Win32.Style(this.Hwnd) : 0x00C80000, ex := this.Hwnd ? Win32.ExStyle(this.Hwnd) : 0
        DllCall("AdjustWindowRectExForDpi", "ptr", rc, "uint", st, "int", 0, "uint", ex, "uint", dpi)
        return {w: NumGet(rc, 8, "int") - NumGet(rc, 0, "int"), h: NumGet(rc, 12, "int") - NumGet(rc, 4, "int")}
    }

    static _TextW(str, font) {
        DllCall("SelectObject", "ptr", this._dc, "ptr", this._f.%font%, "ptr")
        sz := Buffer(8, 0)
        DllCall("GetTextExtentPoint32W", "ptr", this._dc, "str", str, "int", StrLen(str), "ptr", sz)
        return NumGet(sz, 0, "int")
    }

    static _BtnW(label) {
        D := this.DIP, Z := this._geo.Z
        return Max(Z(D.BTN_MIN), this._TextW(label, "body") + 2 * Z(D.BTN_PAD))
    }

    ; the buttons of the window and of the cards: name -> {rect, label, primary}
    static _LayoutButtons() {
        g := this._geo, D := this.DIP, Z := g.Z, gap := Z(D.BTN_GAP)
        btns := Map()
        t := g.btnTop, b := t + g.btnH
        w := this._BtnW("Reset all")
        btns["reset"] := {rect: Win32.LTRB(g.pad, t, g.pad + w, b), label: "Reset all", primary: false}
        w := this._BtnW("Apply"), r := g.w - g.pad
        btns["apply"] := {rect: Win32.LTRB(r - w, t, r, b), label: "Apply", primary: true}
        r := r - w - gap, w := this._BtnW("Cancel")
        btns["cancel"] := {rect: Win32.LTRB(r - w, t, r, b), label: "Cancel", primary: false}
        cp := Z(D.CARD_PAD), cr := g.card, t := g.cBtnTop, b := t + g.btnH
        w := this._BtnW("Use default")
        btns["cdefault"] := {rect: Win32.LTRB(cr.l + cp, t, cr.l + cp + w, b), label: "Use default", primary: false}
        r := cr.r - cp, w := this._BtnW("Use it")
        btns["use"] := {rect: Win32.LTRB(r - w, t, r, b), label: "Use it", primary: true}
        w2 := this._BtnW("Cancel")
        btns["ccancel"] := {rect: Win32.LTRB(r - w - gap - w2, t, r - w - gap, b), label: "Cancel", primary: false}
        btns["ccancel1"] := {rect: Win32.LTRB(r - w2, t, r, b), label: "Cancel", primary: false}
        w := this._BtnW("Discard")
        btns["discard"] := {rect: Win32.LTRB(r - w, t, r, b), label: "Discard", primary: false}
        w2 := this._BtnW("Keep editing")
        btns["keep"] := {rect: Win32.LTRB(r - w - gap - w2, t, r - w - gap, b), label: "Keep editing", primary: true}
        this._btns := btns
    }

    ; the buttons that are on the screen now, in Tab order, with whether each is enabled
    static _VisibleButtons() {
        out := []
        switch this.State {
            case "list", "applying", "drain":
                out.Push({name: "reset", on: this._ResetEnabled()}, {name: "cancel", on: this.State = "list"}, {name: "apply", on: this._ApplyEnabled()})
            case "wait", "listen":
                if this._ShowUseDefault()
                    out.Push({name: "cdefault", on: true})
                out.Push({name: "ccancel1", on: true})
            case "confirm":
                if this._ShowUseDefault()
                    out.Push({name: "cdefault", on: true})
                out.Push({name: "ccancel", on: true}, {name: "use", on: true})
            case "question":
                out.Push({name: "keep", on: true}, {name: "discard", on: true})
        }
        return out
    }

    static _ShowUseDefault() {
        c := this._cap
        if !c
            return false
        r := this.Model.rows[c.row]
        return r.hasDefault && !(r.key == r.default)
    }

    static _CardShown() => this.State = "wait" || this.State = "listen" || this.State = "confirm" || this.State = "question"

    ; ---------------------------------------------------------------- drawing

    static Render() {
        g := this._geo, P := this._pal, D := this.DIP, Z := g.Z, ln := g.line
        this._Fill(0, 0, g.w, g.h, P.panelBg)
        ; intro or banner
        if this.Banner != ""
            this._Text(this.Banner, g.intro, "body", this.BannerKind = "warn" ? P.warn : P.danger, 0x8000)
        else
            this._Text("Click a shortcut, then press the new keys. Nothing is saved until Apply.", g.intro, "body", P.text2, 0x8000)
        ; the list
        this._Ring(g.list, ln, P.divider)
        I := g.inner
        this._FillR(I, P.listBg)
        this._ClampScroll()
        DllCall("IntersectClipRect", "ptr", this._dc, "int", I.l, "int", I.t, "int", I.r, "int", I.b)
        lh := g.lineH
        for k, it in this.Items {
            top := I.t + (k - 1) * lh - this.Scroll
            if top + lh <= I.t || top >= I.b
                continue
            rc := Win32.LTRB(I.l, top, g.sb.l, top + lh)
            if it.kind = "group" {
                this._Text(it.name, Win32.LTRB(g.colGroup, top, g.stateR, top + lh), "bold", P.text, 0x8000)
                continue
            }
            this._DrawRow(it.r, rc)
        }
        ; scroll bar
        th := this._Thumb()
        if IsObject(th)
            this._FillR(th, this._drag != "" || this._hover = "thumb" ? P.text2 : P.scroll)
        DllCall("SelectClipRgn", "ptr", this._dc, "ptr", 0)
        ; under the list
        this._FillR(g.div, P.divider)
        this._DrawDetail()
        this._Text(this._HintText(), g.hint, "body", P.text2, 0x8000)
        ; buttons and summary
        this.Summary := this._SummaryText(&sumColor)
        if this.State = "applying"
            this.Summary := "Restarting...", sumColor := P.text2
        for name in ["reset", "cancel", "apply"]
            this._DrawButton(name, this._BtnEnabled(name))
        sr := Win32.LTRB(this._btns["reset"].rect.r + Z(D.BTN_GAP), g.btnTop, this._btns["cancel"].rect.l - Z(D.BTN_GAP), g.btnTop + g.btnH)
        this._Text(this.Summary, sr, "body", sumColor, 0x8002)
        if this._CardShown()
            this._DrawCard()
        this._LogView()
    }

    static _BtnEnabled(name) {
        for b in this._VisibleButtons()
            if b.name = name
                return b.on
        return false                        ; the window's buttons are off while a card is up
    }

    static _DrawRow(i, rc) {
        g := this._geo, P := this._pal, r := this.Model.rows[i]
        id := "row:" i
        bg := ""
        if this._pressed = id && this._hover = id
            bg := P.tilePressed
        else if this.Cur = id || this._hover = id || this._cap && this._cap.row = i
            bg := P.tileHover
        if bg != ""
            this._FillR(rc, bg)
        if this.Cur = id && this.CurBy = "keys" && !this._CardShown()
            this._Ring(rc, g.ring, P.focus)
        if this._IsChanged(r)
            this._Fill(rc.l, rc.t, rc.l + g.barW, rc.b, P.accent)
        ro := !r.editable
        this._Text(r.label, Win32.LTRB(g.colLabel, rc.t, g.colKeys - g.Z.Call(8), rc.b), "body", ro ? P.text2 : P.text, 0x8000)
        st := this._StateWord(i)
        keysR := st.word != "" ? g.stateL - g.Z.Call(4) : g.stateR
        parts := this._ChordParts(r)
        x := g.colKeys
        if parts.mods != "" {
            x += this._Text(parts.mods, Win32.LTRB(x, rc.t, keysR, rc.b), "body", P.text2, 0)
        }
        if parts.key != "" && x < keysR
            this._Text(parts.key, Win32.LTRB(x, rc.t, keysR, rc.b), parts.plain ? "body" : "bold", ro ? P.text2 : P.text, 0x8000)
        if st.word != ""
            this._Text(st.word, Win32.LTRB(g.stateL, rc.t, g.stateR, rc.b), "body", st.color, 0x2)
    }

    ; {mods: "Ctrl+Win+Alt+", key: "Left", plain}: how a row's pending chord is drawn
    static _ChordParts(r) {
        if r.kind = "line"
            return {mods: "", key: "", plain: true}
        if r.kind = "modifier"
            return {mods: "", key: RTrim(Shortcut.ModText(r.key), "+"), plain: false}
        p := Shortcut.Parse(r.key)
        if !p.ok
            return {mods: "", key: r.key, plain: true}
        s := Shortcut.Split(this.ChordOf(r, this.PendingModifier()))
        return {mods: Shortcut.ModText(s.mods), key: Shortcut.KeyText(s.key), plain: false}
    }

    static RowText(r) {
        p := this._ChordParts(r)
        return p.mods p.key
    }

    static _DrawDetail() {
        g := this._geo, P := this._pal, Z := g.Z
        i := 0
        if this._cap
            i := this._cap.row
        else if SubStr(this.Cur, 1, 4) = "row:"
            i := Integer(SubStr(this.Cur, 5))
        else if SubStr(this._hover, 1, 4) = "row:"
            i := Integer(SubStr(this._hover, 5))
        if this._flash != "" {
            this.Detail := this._flash
            this._Text(this._flash, g.detail, "body", this._flashKind = "warn" ? P.warn : P.danger, 0x8000)
            return
        }
        if i > this.Model.rows.Length
            i := 0
        if !i {
            n := 0
            for r in this.Model.rows
                n += r.kind = "key"
            this.Detail := n " shortcuts in hotkeys.ahk"
            this._Text(this.Detail, g.detail, "body", P.text2, 0x8000)
            return
        }
        r := this.Model.rows[i], f := this.Found.Has(i) ? this.Found[i] : []
        txt := "", color := P.text2
        if f.Length {
            for x in f
                txt .= (txt = "" ? "" : "  ") x.text
            color := P.warn
            for x in f
                if x.kind = "block"
                    color := P.danger
        } else if this._IsChanged(r)
            txt := "was " this._FileChordText(r)
        else if r.hasDefault && !(r.key == r.default) && r.editable
            txt := "default: " this._DefaultText(r)
        else if !r.editable
            txt := r.why
        else if r.kind = "key" && Shortcut.Parse(r.key).own
            txt := "has its own modifiers, does not follow the shared one"
        this.Detail := r.label (txt != "" ? "  " txt : "")
        w := this._Text(r.label, g.detail, "body", P.text, 0x8000)
        if txt != ""
            this._Text(txt, Win32.LTRB(g.detail.l + w + Z(this.DIP.HINT_GAP), g.detail.t, g.detail.r, g.detail.b), "body", color, 0x8000)
    }

    static _FileChordText(r) {
        if r.kind = "modifier"
            return RTrim(Shortcut.ModText(r.fileKey), "+")
        pm := ""
        for x in this.Model.rows
            if x.kind = "modifier"
                pm := x.fileKey
        return Shortcut.Text(Shortcut.Hotkey(pm, r.fileKey))
    }

    static _DefaultText(r) {
        if r.kind = "modifier"
            return RTrim(Shortcut.ModText(r.default), "+")
        return Shortcut.Text(Shortcut.Hotkey(this.PendingModifier(), r.default))
    }

    static _HintText() {
        switch this.State {
            case "wait", "listen": return "Esc: cancel"
            case "confirm": return "Enter: use it anyway    Esc: keep the old one    or press another shortcut"
            case "question": return "Enter: choose    Tab: switch    Esc: keep editing"
            case "applying": return ""
        }
        return "Enter: change    Delete: back to default    Tab: buttons    Esc: close"
    }

    static _SummaryText(&color) {
        P := this._pal
        color := P.text2
        if this.Model.readOnly
            return "Read-only"
        dupIds := Map(), firstBlock := "", warnRows := 0
        pm := this.PendingModifier()
        for i, list in this.Found {
            w := false
            for x in list {
                if x.id = "F1"
                    dupIds[Shortcut.Id(this.ChordOf(this.Model.rows[i], pm))] := 1
                else if x.kind = "block" && firstBlock = ""
                    firstBlock := x.text
                else if x.kind = "warn"
                    w := true
            }
            warnRows += w
        }
        if dupIds.Count {
            color := P.danger
            return dupIds.Count " duplicate" (dupIds.Count > 1 ? "s" : "") ": give one of them another key"
        }
        if firstBlock != "" {
            color := P.danger
            return firstBlock
        }
        n := this._ChangedCount()
        if !n
            return "No changes"
        return n " changed" (warnRows ? ", " warnRows " warning" (warnRows > 1 ? "s" : "") : "")
    }

    static _DrawButton(name, enabled) {
        b := this._btns[name], P := this._pal, g := this._geo, rc := b.rect
        id := "btn:" name
        over := this._hover = id && enabled, pressed := this._pressed = id && over
        cur := this.Cur = id && this.CurBy = "keys"
        if b.primary {
            bg := !enabled ? P.tileHover : over || pressed ? P.accentSoft : P.accent       ; off: as an ordinary button that is off
            fg := !enabled ? P.text2 : over || pressed ? P.onSoft : P.onAccent
        } else {
            bg := !enabled ? P.tileHover : over || pressed ? P.tilePressed : P.tileHover
            fg := enabled ? P.text : P.text2
        }
        this._FillR(rc, bg)
        if cur && enabled {
            this._Ring(rc, g.ring, P.focus)
            if b.primary
                this._Ring(Win32.LTRB(rc.l + g.ring, rc.t + g.ring, rc.r - g.ring, rc.b - g.ring), g.line, P.panelBg)
        }
        this._Text(b.label, rc, "body", fg, 0x1)
    }

    static _DrawCard() {
        g := this._geo, P := this._pal, cardR := g.card
        this._FillR(cardR, P.panelBg)
        this._Ring(cardR, g.line, P.thumbBorder)
        if this.State = "question" {
            n := this._ChangedCount()
            this._Text("Edit shortcuts", g.cLabel, "body", P.text2, 0x8000)
            this._Text("Discard " n " change" (n = 1 ? "" : "s") "?", g.cTitle, "title", P.text, 0x8000)
            this._Text("Nothing has been written to hotkeys.ahk.", g.cNow, "body", P.text2, 0x8000)
            this._DrawButton("keep", true), this._DrawButton("discard", true)
            return
        }
        c := this._cap, r := this.Model.rows[c.row]
        this._Text(r.label, g.cLabel, "body", P.text2, 0x8000)
        this._Text(c.kind = "mod" ? "Hold the new modifier keys, then let go" : "Press the new shortcut", g.cTitle, "title", P.text, 0x8000)
        this._Text(c.big, g.cBig, "big", P.accent, 0x8000)
        this._Text("Now: " this.RowText(r), g.cNow, "body", P.text2, 0x8000)
        if c.msg != "" {
            NumPut("int", g.cMsg.l, "int", g.cMsg.t, "int", g.cMsg.r, "int", g.cMsg.b, this._rc)
            DllCall("SelectObject", "ptr", this._dc, "ptr", this._f.body, "ptr")
            DllCall("SetTextColor", "ptr", this._dc, "uint", SnapPicker._Bgr(c.msgKind = "warn" ? P.warn : c.msgKind = "danger" ? P.danger : P.text2))
            DllCall("DrawTextW", "ptr", this._dc, "str", c.msg, "int", -1, "ptr", this._rc, "uint", 0x10 | 0x800 | 0x8000 | 0x2000)   ; WORDBREAK NOPREFIX END_ELLIPSIS EDITCONTROL
        }
        for b in this._VisibleButtons()
            this._DrawButton(b.name, b.on)
    }

    static _Thumb() {
        g := this._geo, I := g.inner
        total := this.Items.Length * g.lineH, inner := I.h
        if total <= inner
            return ""
        th := Max(g.Z.Call(this.DIP.SB_MIN), inner * g.lines // this.Items.Length)
        top := I.t + Round(this.Scroll / (total - inner) * (inner - th))
        x := g.sb.l + (g.sb.w - g.Z.Call(this.DIP.SB_W)) // 2
        return Win32.LTRB(x, top, x + g.Z.Call(this.DIP.SB_W), top + th)
    }

    static _MaxScroll() => Max(0, this.Items.Length * this._geo.lineH - this._geo.inner.h)

    static _ClampScroll() {
        if IsObject(this._geo)
            this.Scroll := Max(0, Min(this.Scroll, this._MaxScroll()))
    }

    static _Fill(l, t, r, b, color) {
        static brush := DllCall("GetStockObject", "int", 18, "ptr")
        if r <= l || b <= t
            return
        NumPut("int", l, "int", t, "int", r, "int", b, this._rc)
        DllCall("SetDCBrushColor", "ptr", this._dc, "uint", SnapPicker._Bgr(color))
        DllCall("FillRect", "ptr", this._dc, "ptr", this._rc, "ptr", brush)
    }

    static _FillR(rc, color) => this._Fill(rc.l, rc.t, rc.r, rc.b, color)

    static _Ring(rc, w, color) {
        this._Fill(rc.l, rc.t, rc.r, rc.t + w, color)
        this._Fill(rc.l, rc.b - w, rc.r, rc.b, color)
        this._Fill(rc.l, rc.t + w, rc.l + w, rc.b - w, color)
        this._Fill(rc.r - w, rc.t + w, rc.r, rc.b - w, color)
    }

    ; one line of text, vertically centred in rc; flags DT_CENTER 1, DT_RIGHT 2, DT_END_ELLIPSIS 0x8000.
    ; Returns the drawn width.
    static _Text(str, rc, font, color, flags := 0) {
        if str = "" || rc.r <= rc.l
            return 0
        DllCall("SelectObject", "ptr", this._dc, "ptr", this._f.%font%, "ptr")
        DllCall("SetTextColor", "ptr", this._dc, "uint", SnapPicker._Bgr(color))
        sz := Buffer(8, 0)
        DllCall("GetTextExtentPoint32W", "ptr", this._dc, "str", str, "int", StrLen(str), "ptr", sz)
        NumPut("int", rc.l, "int", rc.t, "int", rc.r, "int", rc.b, this._rc)
        DllCall("DrawTextW", "ptr", this._dc, "str", str, "int", -1, "ptr", this._rc, "uint", flags | 0x4 | 0x20 | 0x800)
        return Min(NumGet(sz, 0, "int"), rc.r - rc.l)
    }

    static Present() {
        if !this.Hwnd
            return
        hdc := DllCall("GetDC", "ptr", this.Hwnd, "ptr")
        DllCall("BitBlt", "ptr", hdc, "int", 0, "int", 0, "int", this._geo.w, "int", this._geo.h, "ptr", this._dc, "int", 0, "int", 0, "uint", 0x00CC0020)
        DllCall("ReleaseDC", "ptr", this.Hwnd, "ptr", hdc)
    }

    static _Redraw() {
        if !this._inited || !IsObject(this._geo)
            return
        old := Win32.EnterPhysical()
        try {
            this.Render()
            if this.IsOpen
                this.Present()
        } finally
            Win32.LeavePhysical(old)
    }

    static _SetBanner(text, kind) {
        this.Banner := text, this.BannerKind := kind
        if this.State = "applying"
            this.State := "list"
        this._Redraw()
    }

    static _SetFlash(text, kind) {
        this._flash := text, this._flashKind := kind
        this._Redraw()
    }

    ; ================================================================ input

    static _Mine(hwnd) => hwnd = this.Hwnd && this.IsOpen

    static _OnPaint(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd || !this.Hwnd
            return
        ps := Buffer(72, 0)
        hdc := DllCall("BeginPaint", "ptr", hwnd, "ptr", ps, "ptr")
        if IsObject(this._geo)
            DllCall("BitBlt", "ptr", hdc, "int", 0, "int", 0, "int", this._geo.w, "int", this._geo.h, "ptr", this._dc, "int", 0, "int", 0, "uint", 0x00CC0020)
        DllCall("EndPaint", "ptr", hwnd, "ptr", ps)
        return 0
    }

    static _OnErase(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd && this.Hwnd
            return 1
    }

    static _Xy(lParam) => {x: lParam << 48 >> 48, y: lParam << 32 >> 48}

    ; what is under a client point: "btn:<name>", "row:<i>", "group", "thumb", "sbUp", "sbDown", "list", "card", ""
    static _HitTest(x, y) {
        g := this._geo
        Inside(rc) => x >= rc.l && x < rc.r && y >= rc.t && y < rc.b
        for b in this._VisibleButtons()
            if Inside(this._btns[b.name].rect)
                return b.on ? "btn:" b.name : "disabled"
        if this._CardShown()
            return Inside(g.card) ? "card" : "outside"
        I := g.inner
        if Inside(g.sb) {
            th := this._Thumb()
            if !IsObject(th)
                return "list"
            return y < th.t ? "sbUp" : y >= th.b ? "sbDown" : "thumb"
        }
        if Inside(I) {
            k := (y - I.t + this.Scroll) // g.lineH + 1
            if k >= 1 && k <= this.Items.Length
                return this.Items[k].kind = "row" ? "row:" this.Items[k].r : "group"
            return "list"
        }
        return ""
    }

    static _OnMouseMove(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        p := this._Xy(lParam)
        if !this._tracking {
            tme := Buffer(24, 0)
            NumPut("uint", 24, "uint", 2, tme), NumPut("ptr", hwnd, tme, 8)
            this._tracking := DllCall("TrackMouseEvent", "ptr", tme)
        }
        if IsObject(this._drag) {
            g := this._geo, I := g.inner, th := this._Thumb()
            if IsObject(th) {
                span := I.h - th.h, total := this.Items.Length * g.lineH - I.h
                top := this._drag.top + (p.y - this._drag.y)
                this.Scroll := span > 0 ? Round((top - I.t) / span * total) : 0
                this._ClampScroll()
                this._Redraw()
            }
            return 0
        }
        h := this._HitTest(p.x, p.y)
        h := SubStr(h, 1, 4) = "row:" || SubStr(h, 1, 4) = "btn:" || h = "thumb" ? h : ""
        if h != this._hover {
            this._hover := h
            this._Redraw()
        }
        return 0
    }

    static _OnMouseLeave(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd
            return
        this._tracking := false
        if this._hover != "" && !this._mouseCapture {
            this._hover := ""
            this._Redraw()
        }
        return 0
    }

    static _OnLButtonDown(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        p := this._Xy(lParam)
        h := this._HitTest(p.x, p.y)
        if this.State = "applying"
            return 0
        if h = "outside" && (this.State = "listen" || this.State = "wait" || this.State = "confirm") {
            this._Cancel()
            return 0
        }
        if h = "thumb" {
            this._drag := {y: p.y, top: this._Thumb().t}
            DllCall("SetCapture", "ptr", hwnd), this._mouseCapture := true
            this._Redraw()
            return 0
        }
        if h = "sbUp" || h = "sbDown" {
            this.Scroll += (h = "sbUp" ? -1 : 1) * (this._geo.lines - 1) * this._geo.lineH
            this._ClampScroll(), this._Redraw()
            return 0
        }
        if SubStr(h, 1, 4) = "row:" || SubStr(h, 1, 4) = "btn:" {
            this._pressed := h, this._hover := h
            DllCall("SetCapture", "ptr", hwnd), this._mouseCapture := true
            this._Redraw()
        }
        return 0
    }

    static _OnLButtonUp(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        p := this._Xy(lParam)
        pressed := this._pressed
        this._pressed := ""
        if this._mouseCapture
            DllCall("ReleaseCapture"), this._mouseCapture := false
        if IsObject(this._drag) {
            this._drag := ""
            this._Redraw()
            return 0
        }
        h := this._HitTest(p.x, p.y)
        if pressed != "" && h = pressed {
            if SubStr(h, 1, 4) = "row:" {
                i := Integer(SubStr(h, 5))
                this.Cur := h, this.CurBy := "mouse"
                if this.State = "list" && this.Model.rows[i].editable
                    this.Capture(i)
                else
                    this._Redraw()
            } else
                this._Press(SubStr(h, 5), "mouse")
        } else
            this._Redraw()
        return 0
    }

    static _OnCaptureChanged(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd
            this._mouseCapture := false
    }

    static _OnWheel(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        if this._CardShown()
            return 0
        delta := (wParam >> 16) & 0xFFFF
        delta := delta >= 0x8000 ? delta - 0x10000 : delta
        this.Scroll -= Round(delta / 120 * 3 * this._geo.lineH)
        this._ClampScroll()
        this._Redraw()
        return 0
    }

    ; a button, by mouse or keyboard
    static _Press(name, by) {
        this._Log("press", {button: name, by: by})
        switch name {
            case "apply":
                if this._ApplyEnabled()
                    this.Apply()
            case "cancel":
                this._RequestClose("cancel")
            case "reset":
                this.ResetAll()
            case "keep":
                this.State := "list", this.Cur := "btn:cancel"
                this._Redraw()
            case "discard":
                this.Close(true, "discard")
            case "ccancel", "ccancel1":
                this._Cancel()
            case "use":
                if this._cap && this._cap.cand != ""
                    this._Accept(this._cap.cand)
            case "cdefault":
                if this._cap {
                    r := this.Model.rows[this._cap.row]
                    if r.hasDefault
                        this._Accept(r.default)
                }
        }
    }

    static _RequestClose(why) {
        if this.State = "applying"
            return
        if this.State = "question" {
            this.State := "list", this._Redraw()
            return
        }
        this.Close(false, why)
    }

    ; every editable row with a default back to it, as pending changes
    static ResetAll() {
        if this.Model.readOnly
            return
        n := 0
        for r in this.Model.rows
            if r.editable && r.hasDefault && !(r.key == r.default)
                this._Log("set", {row: r.id, from: r.key, to: r.default, by: "reset"}), r.key := r.default, n++
        this._Recompute()
        this._Redraw()
        this._LogModel()
        return n
    }

    static ResetRow(i) {
        r := this.Model.rows[i]
        if !r.editable || !r.hasDefault || r.key == r.default
            return false
        this._Log("set", {row: r.id, from: r.key, to: r.default, by: "delete"})
        r.key := r.default
        this._Recompute()
        this._Redraw()
        this._LogModel()
        return true
    }

    static _OnKeyDown(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        vk := wParam & 0xFF, rep := (lParam >> 30) & 1
        this._flash := ""
        if this.State = "question" {
            if rep
                return 0
            switch vk {
                case 0x1B: this.State := "list", this.Cur := "btn:cancel", this._Redraw()
                case 0x0D, 0x20: this._Press(SubStr(this.Cur, 5), "keys")
                case 0x09, 0x25, 0x27, 0x26, 0x28:
                    this.Cur := this.Cur = "btn:keep" ? "btn:discard" : "btn:keep", this.CurBy := "keys", this._Redraw()
            }
            return 0
        }
        if this.State != "list"
            return 0                                        ; the capture has the keyboard; applying: nothing
        ctrl := GetKeyState("Ctrl"), shift := GetKeyState("Shift")
        isRow := SubStr(this.Cur, 1, 4) = "row:"
        switch vk {
            case 0x26, 0x28, 0x21, 0x22, 0x24, 0x23:             ; Up Down PgUp PgDn Home End
                this._MoveRow(vk)
            case 0x0D, 0x20, 0x71:                               ; Enter Space F2
                if rep
                    return 0
                if vk = 0x0D && ctrl {
                    if this._ApplyEnabled()
                        this._Press("apply", "keys")
                } else if isRow {
                    i := Integer(SubStr(this.Cur, 5))
                    if this.Model.rows[i].editable
                        this.Capture(i)
                } else if SubStr(this.Cur, 1, 4) = "btn:"
                    this._Press(SubStr(this.Cur, 5), "keys")
            case 0x2E, 0x08:                                     ; Delete Backspace
                if !rep && isRow
                    this.ResetRow(Integer(SubStr(this.Cur, 5)))
            case 0x09:                                           ; Tab
                if !rep
                    this._Tab(shift ? -1 : 1)
            case 0x25, 0x27:                                     ; Left Right on a button
                if !isRow && SubStr(this.Cur, 1, 4) = "btn:"
                    this._Tab(vk = 0x25 ? -1 : 1, true)
            case 0x1B:
                if !rep
                    this._RequestClose("esc")
        }
        return 0
    }

    static _OnSysKeyDown(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if hwnd != this.Hwnd
            return
        if (wParam & 0xFF) = 0x73 && this.IsOpen                ; Alt+F4
            this._RequestClose("altf4")
        return 0
    }

    static _OnSysCommand(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd && (wParam & 0xFFF0) = 0xF100       ; SC_KEYMENU
            return 0
    }

    static _OnActivate(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd
            return
        if (wParam & 0xFFFF) = 0 && this._cap
            SetTimer(() => ShortcutEditor._cap ? ShortcutEditor._EndCapture("focus") : 0, -1)
    }

    static _OnSession(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd && this._cap
            SetTimer(() => ShortcutEditor._cap ? ShortcutEditor._EndCapture("session") : 0, -1)
    }

    static _OnDpiChanged(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd
            return
        dpi := wParam & 0xFFFF
        if IsObject(this._geo) && dpi != this._geo.dpi {
            if this._cap
                this._EndCapture("dpi")
            old := Win32.EnterPhysical()
            try {
                x := NumGet(lParam, 0, "int"), y := NumGet(lParam, 4, "int")
                mi := Win32.MonitorInfo(Win32.MonitorOfPoint(x + 10, y + 10))
                this._Prepare(dpi, mi.work)
                sz := this._OuterSize(dpi)
                this.Render()
                Win32.SetPos(this.Hwnd, x, y, sz.w, sz.h, 0x0014)
                this.Present()
                this._Log("dpi", {dpi: dpi, window: Win32.RectStr(Win32.Rect(this.Hwnd))})
            } finally
                Win32.LeavePhysical(old)
        }
        return 0
    }

    static _OnDisplayChange(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd || !this.IsOpen
            return
        if this._cap
            this._EndCapture("display")
        SetTimer(ObjBindMethod(ShortcutEditor, "_OnScreenCheck"), -200)
    }

    static _OnScreenCheck() {
        if !this.IsOpen
            return
        r := Win32.Rect(this.Hwnd)
        if !IsObject(r)
            return
        rb := Buffer(16, 0)
        NumPut("int", r.l, "int", r.t, "int", r.r, "int", r.b, rb)
        if DllCall("MonitorFromRect", "ptr", rb, "uint", 0, "ptr")                ; MONITOR_DEFAULTTONULL
            return
        mi := Win32.MonitorInfo(DllCall("MonitorFromPoint", "int64", 0, "uint", 1, "ptr"))
        x := mi.work.l + (mi.work.w - r.w) // 2, y := mi.work.t + (mi.work.h - r.h) // 2
        Win32.SetPos(this.Hwnd, Max(x, mi.work.l), Max(y, mi.work.t), r.w, r.h, 0x0015)
    }

    ; Up Down PgUp PgDn Home End through the rows (group lines skipped); from a button: back to the last row
    static _MoveRow(vk) {
        rows := []
        for it in this.Items
            if it.kind = "row"
                rows.Push(it.r)
        if !rows.Length
            return
        pos := 0
        if SubStr(this.Cur, 1, 4) = "row:" {
            cr := Integer(SubStr(this.Cur, 5))
            for k, r in rows
                if r = cr
                    pos := k
        } else if SubStr(this._lastRow, 1, 4) = "row:" {
            cr := Integer(SubStr(this._lastRow, 5))
            for k, r in rows
                if r = cr
                    pos := k
            if vk = 0x26 || vk = 0x28 {
                this._SetCurRow(rows[Max(pos, 1)])
                return
            }
        }
        switch vk {
            case 0x26: pos := Max(pos - 1, 1)
            case 0x28: pos := Min(pos + 1, rows.Length)
            case 0x21: pos := Max(pos - 13, 1)
            case 0x22: pos := Min(pos + 13, rows.Length)
            case 0x24: pos := 1
            case 0x23: pos := rows.Length
        }
        this._SetCurRow(rows[Max(pos, 1)])
    }

    static _lastRow := ""

    static _SetCurRow(i) {
        this.Cur := "row:" i, this.CurBy := "keys", this._lastRow := this.Cur
        ; scroll it into view
        g := this._geo
        for k, it in this.Items
            if it.kind = "row" && it.r = i {
                top := (k - 1) * g.lineH
                if k = 2 && this.Items[1].kind = "group"
                    top := 0
                if top < this.Scroll
                    this.Scroll := top
                else if (k * g.lineH) > this.Scroll + g.inner.h
                    this.Scroll := k * g.lineH - g.inner.h
            }
        this._ClampScroll()
        this._Redraw()
    }

    ; Tab: the list (its current row), then the enabled buttons, and around; noList: only the buttons
    static _Tab(dir, noList := false) {
        order := []
        if !noList
            order.Push(SubStr(this._lastRow, 1, 4) = "row:" ? this._lastRow : "row:" this._FirstRow())
        for b in this._VisibleButtons()
            if b.on
                order.Push("btn:" b.name)
        if !order.Length
            return
        k := 0
        for j, id in order
            if id = this.Cur || SubStr(this.Cur, 1, 4) = "row:" && SubStr(id, 1, 4) = "row:"
                k := j
        k := k = 0 ? 1 : Mod(k - 1 + dir + order.Length, order.Length) + 1
        if SubStr(this.Cur, 1, 4) = "row:"
            this._lastRow := this.Cur
        this.Cur := order[k], this.CurBy := "keys"
        if SubStr(this.Cur, 1, 4) = "row:"
            this._SetCurRow(Integer(SubStr(this.Cur, 5)))
        else
            this._Redraw()
    }

    ; ================================================================ files and bytes

    ; every byte of the file, a byte order mark included (FileOpen would step over one; FileRead RAW does not)
    static _ReadBytes(path) {
        try
            return FileRead(path, "RAW")
        return ""
    }

    static _Decode(bytes) {
        z := Buffer(bytes.Size + 4, 0)
        if bytes.Size
            DllCall("RtlMoveMemory", "ptr", z, "ptr", bytes, "uptr", bytes.Size)
        return StrGet(z, "UTF-8")
    }

    static _Encode(text) {
        n := StrPut(text, "UTF-8")
        b := Buffer(n, 0)
        StrPut(text, b, "UTF-8")
        b.Size := n - 1
        return b
    }

    static _SameBytes(a, b) => IsObject(a) && IsObject(b) && a.Size = b.Size
        && (a.Size = 0 || DllCall("ntdll\RtlCompareMemory", "ptr", a, "ptr", b, "uptr", a.Size, "uptr") = a.Size)

    static _Crc(b) => b.Size ? DllCall("ntdll\RtlComputeCrc32", "uint", 0, "ptr", b, "uint", b.Size, "uint") : 0

    ; step 3: hotkeys.ahk -> hotkeys.ahk.bak. CopyFile copies the read-only attribute and refuses a read-only
    ; destination, so the .bak is made writable before and after: one read-only hotkeys.ahk must not block
    ; every later Apply. Throws on failure.
    static _Backup(path) {
        if FileExist(path ".bak")
            FileSetAttrib("-R", path ".bak")
        this._Copy(path, path ".bak")
        FileSetAttrib("-R", path ".bak")
    }

    ; CopyFile, overwriting; throws an OSError with Windows' own message (FileCopy's says only "Failed")
    static _Copy(src, dst) {
        if !DllCall("CopyFileW", "str", src, "str", dst, "int", 0)
            throw OSError(A_LastError)
    }

    ; every roll-back: hotkeys.ahk.bak -> hotkeys.ahk. "" when done, else Windows' message.
    static _PutBack(path) {
        if !FileExist(path ".bak")
            return "hotkeys.ahk.bak is missing"
        try {
            this._Copy(path ".bak", path)
            return ""
        } catch as e
            return this._ErrText(e)
    }

    ; the banner when a put-back failed: the broken file is still on disk, say so and where the old one is
    static _PutBackFailed(why, err) => why ", and putting hotkeys.ahk.bak back failed (" err "). hotkeys.ahk is the new file: copy hotkeys.ahk.bak over it by hand."

    static _Marker(path, text) {
        try FileDelete(path ".applied")
        try FileAppend(text "`n", path ".applied", "UTF-8-RAW")
    }

    static _ErrText(e) {
        t := RegExReplace(e.Message, "^\(\d+\)\s*")           ; OSError: "(5) Access is denied." -> "Access is denied."
        if e.Extra != ""
            t .= ": " e.Extra
        return RTrim(Trim(StrReplace(StrReplace(t, "`r", ""), "`n", " ")), ".")
    }

    ; ================================================================ log

    static _Log(ev, fields := "") => this._LogTo(this.LogFile, ev, fields)

    static _LogTo(file, ev, fields := "") {
        if file = ""
            return
        s := '{"t":' Round(Win32.QPC() - this._t0, 1) ',"ev":"' ev '"'
        if IsObject(fields)
            for k, v in fields.OwnProps()
                s .= ',"' k '":' this._Json(v)
        this._Append(s "}`n", file)
    }

    ; a log line; retried, because a reader that has the file open for a moment makes FileAppend fail
    static _Append(line, file) {
        loop 5 {
            try {
                FileAppend(line, file, "UTF-8-RAW")
                return
            }
            Sleep(3)
        }
    }

    static _Json(v) {
        if v is Number
            return String(v)
        v := StrReplace(StrReplace(StrReplace(StrReplace(v, "\", "\\"), '"', '\"'), "`n", "\n"), "`r", "\r")
        return '"' StrReplace(v, "`t", "\t") '"'
    }

    ; the whole list, for the tests: one line, rows [{id, label, text, key, file, state, editable, findings}]
    static _LogModel() {
        if this.LogFile = "" || !IsObject(this.Model)
            return
        rows := ""
        for i, r in this.Model.rows {
            fs := ""
            if this.Found.Has(i)
                for x in this.Found[i]
                    fs .= (fs = "" ? "" : ",") '{"id":"' x.id '","kind":"' x.kind '","text":' this._Json(x.text) '}'
            st := this._StateWord(i)
            rows .= (rows = "" ? "" : ",") '{"id":' this._Json(r.id) ',"label":' this._Json(r.label) ',"text":' this._Json(this.RowText(r))
                . ',"key":' this._Json(r.key) ',"file":' this._Json(r.fileKey) ',"state":"' st.word '","editable":' (r.editable ? 1 : 0)
                . ',"group":' this._Json(this.GroupNames[r.group]) ',"why":' this._Json(r.why) ',"findings":[' fs ']}'
        }
        this._Append('{"t":' Round(Win32.QPC() - this._t0, 1) ',"ev":"model","readOnly":' (this.Model.readOnly ? 1 : 0)
            . ',"banner":' this._Json(this.Banner) ',"rows":[' rows ']}' "`n", this.LogFile)
    }

    ; what is on the screen after a render, for the tests
    static _LogView() {
        if this.LogFile = "" || !this.IsOpen
            return
        c := this._cap
        this._Log("view", {state: this.State, cur: this.Cur, curBy: this.CurBy, scroll: this.Scroll, summary: this.Summary, banner: this.Banner
            , detail: this.Detail, big: c ? c.big : "", msg: c ? c.msg : "", msgKind: c ? c.msgKind : "", apply: this._ApplyEnabled() ? 1 : 0
            , dpi: this._geo.dpi, theme: this._theme})
    }

    static _OnExit(*) {
        if this._cap
            this._EndCapture("exit")
        if this._dc {
            if this._bmpOld
                DllCall("SelectObject", "ptr", this._dc, "ptr", this._bmpOld)
            if this._fontOld
                DllCall("SelectObject", "ptr", this._dc, "ptr", this._fontOld)
            DllCall("DeleteDC", "ptr", this._dc)
        }
        if this._bmp
            DllCall("DeleteObject", "ptr", this._bmp)
        if IsObject(this._f)
            for k in ["body", "bold", "title", "big"]
                DllCall("DeleteObject", "ptr", this._f.%k%)
        this._dc := 0, this._bmp := 0, this._f := ""
    }
}

; Bind the editor's key under the shared modifier (Ctrl+Win+Alt+S by default), add "Edit shortcuts..." to the
; tray menu and keep the file as the script started with it. The last line of hotkeys.ahk: reaching it is the
; sign that a restart after an Apply worked (docs/shortcut-editor-design.md section 8.3).
ShortcutEditorBind(modifier, key, file := A_ScriptDir "\hotkeys.ahk") {
    ShortcutEditor.Bind(modifier, key, file)
}

; ---------------------------------------------------------------- started on its own

; This file was double-clicked: open the editor in main.ahk (start it if it is not running) and exit.
ShortcutEditorLaunch() {
    buf := Buffer(2048)
    DllCall("GetFullPathName", "str", A_LineFile "\..\..\..\main.ahk", "uint", 1024, "ptr", buf, "ptr", 0)
    main := StrGet(buf)
    if !FileExist(main) {
        MsgBox("main.ahk was not found in the project root (" main ").", "Shortcut editor", "Icon!")
        ExitApp()
    }
    DetectHiddenWindows(true)
    SetTitleMatchMode(2)
    win := main " - AutoHotkey ahk_class AutoHotkey"
    hwnd := WinExist(win)
    if !hwnd {
        Run('"' A_AhkPath '" "' main '"')
        hwnd := WinWait(win, , 10)
        if hwnd
            Sleep(300)                     ; let hotkeys.ahk reach ShortcutEditorBind
    }
    if !hwnd {
        MsgBox("main.ahk did not start within 10 seconds, so the shortcut editor cannot open.", "Shortcut editor", "Icon!")
        ExitApp()
    }
    try DllCall("AllowSetForegroundWindow", "uint", WinGetPID(hwnd))
    msg := DllCall("RegisterWindowMessage", "str", "ahk-gordon.OpenShortcutEditor", "uint")
    ok := false, res := 0
    loop 20 {                              ; up to 2 s while a fresh main.ahk binds its keys
        sent := DllCall("SendMessageTimeout", "ptr", hwnd, "uint", msg, "ptr", 0, "ptr", 0, "uint", 2, "uint", 1000, "ptr*", &res)
        if ok := (sent && res = 1)
            break
        Sleep(100)
    }
    if !ok {
        MsgBox("main.ahk is running but did not answer, so the shortcut editor did not open. Use Ctrl+Win+Alt+S or the tray menu.", "Shortcut editor", "Icon!")
        ExitApp()
    }
    ; A main.ahk that has just started may not be allowed to take the focus; this process, which the user just
    ; started, is: bring the window forward from here.
    DetectHiddenWindows(false)
    ed := "Edit shortcuts ahk_class AutoHotkeyGUI ahk_pid " WinGetPID(hwnd)
    if WinWait(ed, , 2) && !WinWaitActive(ed, , 0.5)
        try WinActivate(ed)
    ExitApp()
}
