#Requires AutoHotkey v2.0
#SingleInstance Off
; capture-probe.ahk -- the measurement behind docs/shortcut-editor-design.md section 6: can an AutoHotkey
; window record a whole key chord (Win included, and chords that are hotkeys of this script or of Windows)
; without anything acting on it? A resident window with the same kinds of hotkeys as main.ahk and an
; InputHook that takes every key, started only once no key is down and kept until every key is up again.
; Driven from another process by test/capture-drive.ahk.
;
;   test/vm.sh bg capture-probe.ahk [suspend=0] [drain=0] [capture=0] [hotkeys=0] [dark=1]
;
;   suspend=0   do not Suspend the script's hotkeys while capturing (shows why the editor must)
;   drain=0     stop the hook at the chord's key-down instead of when every key is up again
;   capture=0   never capture: the control run (the driver's checks must then see Windows react)
;   hotkeys=0   register no hotkey at all (with capture=0: what does Windows itself do with a chord?)
;   dark=1      dark caption (DWMWA_USE_IMMERSIVE_DARK_MODE + caption colour), for a look at the frame
;
; Messages to the window "capture-probe": 0x8001 start (wParam 0 = a chord, 1 = modifiers only),
; 0x8002 exit. Log: C:\ahk-gordon\out\capture.jsonl, one JSON line per event.
Persistent
SetWinDelay(-1)
LOGFILE := "C:\ahk-gordon\out\capture.jsonl"
OPT := Map("suspend", 1, "drain", 1, "capture", 1, "dark", 0, "hotkeys", 1)
for a in A_Args
    if RegExMatch(a, "^(\w+)=(.*)$", &m)
        OPT[m[1]] := Integer(m[2])
try FileDelete(LOGFILE)

Log(line) {
    try FileAppend(line "`n", LOGFILE, "UTF-8-RAW")
}

; ---- hotkeys of the same kinds as main.ahk's (plain, buffered, and the pass-through key-up ones)
Fired(name, *) => Log('{"ev":"hotkey","name":"' name '"}')
if OPT["hotkeys"] {
    for k in ["Left", "s", "d", "Space", "Enter"]
        Hotkey("^#!" k, Fired.Bind("^#!" k))
    Hotkey("^#!1", Fired.Bind("^#!1"), "B")
    Hotkey("~*1 up", Fired.Bind("~*1 up"))
    Hotkey("^#!F1", Fired.Bind("^#!F1"), "B")
    Hotkey("~*F1 up", Fired.Bind("~*F1 up"))
    Hotkey("F9", Fired.Bind("F9"))                  ; a hotkey with no modifier at all
}

; ---- the window: an ordinary caption, coloured like the panel (DWMWA_CAPTION_COLOR 35, BORDER_COLOR 34)
G := Gui("-MinimizeBox -MaximizeBox", "capture-probe")
G.BackColor := OPT["dark"] ? "202020" : "F3F3F3"
G.SetFont("s11 c" (OPT["dark"] ? "FFFFFF" : "1A1A1A"), "Segoe UI")
TXT := G.AddText("w420 h60", "idle")
G.OnEvent("Close", (*) => ExitApp())
G.Show("x200 y150 w460 h100")
Bgr(c) => ((c & 0xFF) << 16) | (c & 0xFF00) | ((c >> 16) & 0xFF)
DwmSet(attr, v) => DllCall("dwmapi\DwmSetWindowAttribute", "ptr", G.Hwnd, "uint", attr, "int*", v, "uint", 4, "int")
r20 := DwmSet(20, OPT["dark"] ? 1 : 0)
r35 := DwmSet(35, Bgr(OPT["dark"] ? 0x202020 : 0xF3F3F3))
r34 := DwmSet(34, Bgr(OPT["dark"] ? 0x484848 : 0xBDBDBD))
Log('{"ev":"ready","hwnd":' G.Hwnd ',"dwm20":' r20 ',"dwm35":' r35 ',"dwm34":' r34 ',"ahk":"' A_AhkVersion '"}')
OnMessage(0x8001, (wParam, *) => (SetTimer(() => Cap.Start(wParam ? "mod" : "chord"), -1), 0))
OnMessage(0x8002, (*) => ExitApp())
OnExit((*) => Cap.Stop("exit"))

class Cap {
    static ih := 0, kind := "", done := false, result := "", held := Map(), most := ""
    static timeout := ObjBindMethod(Cap, "Stop", "timeout"), waitTimer := ObjBindMethod(Cap, "WaitTick")
    static waiting := false, t0 := 0

    static ModChar(name) => name ~= "Control$" ? "^" : name ~= "Win$" ? "#" : name ~= "Alt$" ? "!" : name ~= "Shift$" ? "+" : ""

    ; the modifiers held now, as hotkey symbols in the order ^ # ! +
    static Mods() {
        have := Map()
        for , name in this.held
            if (c := this.ModChar(name)) != ""
                have[c] := 1
        s := ""
        for c in ["^", "#", "!", "+"]
            if have.Has(c)
                s .= c
        return s
    }

    ; A key that is down when the hook starts would have its release swallowed, and Windows would go on
    ; believing it is held (measured: Ctrl, Win and Alt held before the start stayed "down" afterwards). So
    ; the capture waits until no key is down (the Enter that started it, modifiers), hotkeys already off.
    static Start(kind) {
        if this.ih || this.waiting || !OPT["capture"]
            return
        this.kind := kind, this.done := false, this.result := "", this.most := ""
        this.held := Map(), this.waiting := true, this.t0 := A_TickCount
        if OPT["suspend"]
            Suspend(true)
        TXT.Value := "..."
        SetTimer(this.waitTimer, 15)
        this.WaitTick()
    }

    ; GetAsyncKeyState, not GetKeyState: the thread's own key state lags behind until it has taken the key's
    ; message off its queue (measured: an Enter sent 30 ms before the start message was not yet "down")
    static KeysDown() {
        s := ""
        loop 254
            if A_Index >= 8 && (DllCall("GetAsyncKeyState", "int", A_Index, "short") & 0x8000)     ; not the mouse buttons
                s .= GetKeyName(Format("vk{:02X}", A_Index)) " "
        return Trim(s)
    }

    static WaitTick() {
        if !this.waiting
            return
        keys := this.KeysDown()
        if keys != "" && A_TickCount - this.t0 < 3000
            return
        SetTimer(this.waitTimer, 0)
        this.waiting := false
        if keys != "" {
            if OPT["suspend"]
                Suspend(false)
            TXT.Value := "a key is stuck: " keys
            Log('{"ev":"stuck","keys":"' keys '"}')
            return
        }
        this.ih := ih := InputHook("L0")
        ih.KeyOpt("{All}", "NS")                        ; every key: tell the script, give it to nobody else
        ih.OnKeyDown := ObjBindMethod(this, "Down")
        ih.OnKeyUp := ObjBindMethod(this, "Up")
        ih.Start()
        SetTimer(this.timeout, -15000)                  ; never keep the keyboard for good
        TXT.Value := this.kind = "mod" ? "Hold the modifier keys..." : "Press the new shortcut..."
        Log('{"ev":"start","kind":"' this.kind '","suspended":' A_IsSuspended ',"waitedMs":' (A_TickCount - this.t0) '}')
    }

    static Down(ih, vk, sc) {
        name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))
        Log('{"ev":"down","vk":' vk ',"sc":' sc ',"name":"' name '","rep":' (this.held.Has(vk) ? 1 : 0) '}')
        isMod := this.ModChar(name) != ""
        fresh := !this.held.Has(vk)
        this.held[vk] := name
        if this.done || !fresh
            return
        if isMod {
            if StrLen(this.Mods()) >= StrLen(this.most)
                this.most := this.Mods()
            TXT.Value := this.Mods() " ..."
            return
        }
        if this.kind = "mod"
            return
        mods := ""
        saved := this.held.Clone()
        this.held.Delete(vk), mods := this.Mods(), this.held := saved
        if name = "Escape" && mods = ""
            return this.End("", "cancel")
        this.End(mods name, "chord")
    }

    static Up(ih, vk, sc) {
        name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))
        Log('{"ev":"up","vk":' vk ',"sc":' sc ',"name":"' name '"}')
        if this.held.Has(vk)
            this.held.Delete(vk)
        if this.kind = "mod" && !this.done && this.ModChar(name) != "" && this.most != ""
            this.End(this.most, "mods")                 ; the first release ends it: the most keys held at once
        if this.done && this.held.Count = 0
            this.Stop("drained")
    }

    static End(result, how) {
        this.done := true, this.result := result
        TXT.Value := how = "cancel" ? "cancelled" : result
        Log('{"ev":"' how '","result":"' result '"}')
        if !OPT["drain"] || this.held.Count = 0
            this.Stop(OPT["drain"] ? "drained" : "nodrain")
    }

    static Stop(why, *) {
        if !this.ih
            return
        this.ih.Stop(), this.ih := 0
        SetTimer(this.timeout, 0)
        if OPT["suspend"]
            Suspend(false)
        Log('{"ev":"end","why":"' why '","result":"' this.result '","suspended":' A_IsSuspended
            . ',"lwin":' GetKeyState("LWin") ',"ctrl":' GetKeyState("Ctrl") ',"alt":' GetKeyState("Alt") ',"shift":' GetKeyState("Shift") '}')
    }
}
