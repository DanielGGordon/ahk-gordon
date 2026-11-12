#Requires AutoHotkey v2.0
; winprobe.ahk -- measurement helpers shared by the test scripts in test/.
; Including it has three side effects, all wanted by every probe:
;   * the thread becomes Per-Monitor-V2 DPI aware, so GetWindowRect, WinMove and the
;     DWM frame are all in physical pixels (set PROBE_DPI_CONTEXT before #Include to override);
;   * WinDelay / WinWait defaults are set for scripted use;
;   * an uncaught error prints to stderr and exits 1 instead of opening a dialog
;     (a dialog would hang `winvm gui` until its timeout).
;
; Vocabulary used everywhere:
;   rect   = GetWindowRect: what WinGetPos / WinMove see. Includes invisible resize borders.
;   frame  = DWMWA_EXTENDED_FRAME_BOUNDS: the frame the user sees, physical pixels.
;   insets = rect minus frame, per side, positive when the rect is bigger: {l,t,r,b}.

SetWinDelay(-1)
DetectHiddenWindows(false)
SetTitleMatchMode(2)
if !IsSet(PROBE_DPI_CONTEXT)
    PROBE_DPI_CONTEXT := -4            ; DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
if PROBE_DPI_CONTEXT
    DllCall("SetThreadDpiAwarenessContext", "ptr", PROBE_DPI_CONTEXT, "ptr")
OnError(ProbeOnError)

ProbeOnError(e, mode) {
    try FileAppend("AHK ERROR: " e.Message " | " e.What " | " e.Extra " | " e.File ":" e.Line "`n" e.Stack "`n", "**")
    ExitApp(1)
}

; ---------------------------------------------------------------- rectangles

RectOf(hwnd) {
    rc := Buffer(16, 0)
    if !DllCall("GetWindowRect", "ptr", hwnd, "ptr", rc)
        return 0
    return RectFromBuf(rc)
}

FrameOf(hwnd) {
    rc := Buffer(16, 0)
    hr := DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", rc, "uint", 16, "int")
    if hr != 0
        return 0
    return RectFromBuf(rc)
}

ClientOf(hwnd) {
    rc := Buffer(16, 0)
    if !DllCall("GetClientRect", "ptr", hwnd, "ptr", rc)
        return 0
    DllCall("MapWindowPoints", "ptr", hwnd, "ptr", 0, "ptr", rc, "uint", 2)
    return RectFromBuf(rc)
}

RectFromBuf(rc) {
    l := NumGet(rc, 0, "int"), t := NumGet(rc, 4, "int"), r := NumGet(rc, 8, "int"), b := NumGet(rc, 12, "int")
    return {l: l, t: t, r: r, b: b, w: r - l, h: b - t}
}

MkRect(l, t, w, h) => {l: l, t: t, r: l + w, b: t + h, w: w, h: h}

; rect minus frame per side. Positive = invisible border of that many pixels on that side.
InsetsOf(hwnd) {
    r := RectOf(hwnd), f := FrameOf(hwnd)
    if !r || !f
        return 0
    return {l: f.l - r.l, t: f.t - r.t, r: r.r - f.r, b: r.b - f.b}
}

RectStr(r) => r ? r.l "," r.t " " r.w "x" r.h : "none"
InsStr(i) => i ? i.l "/" i.t "/" i.r "/" i.b : "none"
RectEq(a, b) => a && b && a.l = b.l && a.t = b.t && a.r = b.r && a.b = b.b

; per-side error of rectangle `got` against `want`: positive = got sticks out past want.
RectErr(got, want) => {l: want.l - got.l, t: want.t - got.t, r: got.r - want.r, b: got.b - want.b}
ErrIsZero(e) => e.l = 0 && e.t = 0 && e.r = 0 && e.b = 0

; ---------------------------------------------------------------- moving

; One compensated move: ask for the window rect that should put the FRAME on (x,y,w,h),
; using the insets measured right now. method: "WinMove" (AutoHotkey's MoveWindow) or
; "SetWindowPos" (no activation, no z-order change, optionally async).
MoveFrameOnce(hwnd, x, y, w, h, method := "WinMove", ins := 0) {
    if !ins
        ins := InsetsOf(hwnd)
    if !ins
        ins := {l: 0, t: 0, r: 0, b: 0}
    X := x - ins.l, Y := y - ins.t, W := w + ins.l + ins.r, H := h + ins.t + ins.b
    if method = "WinMove"
        WinMove(X, Y, W, H, hwnd)
    else
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", X, "int", Y, "int", W, "int", H
            , "uint", 0x0214)   ; SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
    return ins
}

; Move, wait until the frame stops changing, re-measure, correct. Returns
; {passes, ok, frame, err, ms, insets}. `settle` = ms the frame must be unchanged.
MoveFrame(hwnd, x, y, w, h, maxPasses := 4, settle := 60, timeout := 1500, method := "WinMove") {
    want := MkRect(x, y, w, h), t0 := A_TickCount, passes := 0, f := 0
    loop maxPasses {
        passes++
        MoveFrameOnce(hwnd, x, y, w, h, method)
        f := WaitSettled(hwnd, settle, timeout)
        if RectEq(f, want)
            break
    }
    return {passes: passes, ok: RectEq(f, want), frame: f, err: RectErr(f, want)
        , ms: A_TickCount - t0, insets: InsetsOf(hwnd)}
}

; Poll until rect AND frame have both been unchanged for `quiet` ms (or timeout). Returns the frame.
WaitSettled(hwnd, quiet := 60, timeout := 1500) {
    t0 := A_TickCount, last := "", lastChange := A_TickCount, f := 0
    loop {
        f := FrameOf(hwnd), r := RectOf(hwnd)
        sig := RectStr(f) "|" RectStr(r)
        if sig != last
            last := sig, lastChange := A_TickCount
        if A_TickCount - lastChange >= quiet || A_TickCount - t0 >= timeout
            return f
        Sleep(5)
    }
}

; Record every change of rect/frame for `dur` ms. Returns an array of {ms, rect, frame}.
Trace(hwnd, dur := 1000, step := 3) {
    t0 := QPC(), last := "", out := []
    loop {
        ms := QPC() - t0
        f := FrameOf(hwnd), r := RectOf(hwnd)
        sig := RectStr(f) "|" RectStr(r)
        if sig != last {
            last := sig
            out.Push({ms: Round(ms, 1), rect: RectStr(r), frame: RectStr(f)})
        }
        if ms >= dur
            return out
        if step > 0
            Sleep(step)
    }
}

QPC() {
    static f := (DllCall("QueryPerformanceFrequency", "int64*", &q := 0), q)
    DllCall("QueryPerformanceCounter", "int64*", &c := 0)
    return c * 1000 / f
}

; ---------------------------------------------------------------- window facts

WinFacts(hwnd) {
    o := {}
    o.hwnd := hwnd
    o.class := SafeGet(() => WinGetClass(hwnd))
    o.title := SafeGet(() => WinGetTitle(hwnd))
    o.exe := SafeGet(() => WinGetProcessName(hwnd))
    o.pid := SafeGet(() => WinGetPID(hwnd), 0)
    o.style := Format("0x{:08X}", SafeGet(() => WinGetStyle(hwnd), 0))
    o.exstyle := Format("0x{:08X}", SafeGet(() => WinGetExStyle(hwnd), 0))
    o.minmax := SafeGet(() => WinGetMinMax(hwnd), "?")
    o.dpi := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
    ctx := DllCall("GetWindowDpiAwarenessContext", "ptr", hwnd, "ptr")
    o.awareness := DllCall("GetAwarenessFromDpiAwarenessContext", "ptr", ctx, "int")   ; 0 unaware 1 system 2 per-monitor
    o.cloaked := DwmGetInt(hwnd, 14)
    o.rect := RectOf(hwnd)
    o.frame := FrameOf(hwnd)
    o.client := ClientOf(hwnd)
    o.insets := InsetsOf(hwnd)
    return o
}

StyleFlags(hwnd) {
    s := WinGetStyle(hwnd), e := WinGetExStyle(hwnd), out := ""
    for name, bit in Map("CAPTION", 0xC00000, "THICKFRAME", 0x40000, "POPUP", 0x80000000, "BORDER", 0x800000
        , "DLGFRAME", 0x400000, "SYSMENU", 0x80000, "MINBOX", 0x20000, "MAXBOX", 0x10000, "CHILD", 0x40000000)
        if (s & bit) = bit
            out .= name " "
    for name, bit in Map("xTOOLWINDOW", 0x80, "xTOPMOST", 0x8, "xLAYERED", 0x80000, "xNOREDIRECTIONBITMAP", 0x200000
        , "xWINDOWEDGE", 0x100, "xCLIENTEDGE", 0x200, "xAPPWINDOW", 0x40000, "xNOACTIVATE", 0x8000000, "xDLGMODALFRAME", 0x1)
        if (e & bit) = bit
            out .= name " "
    return RTrim(out)
}

SafeGet(fn, dflt := "") {
    try
        return fn()
    catch
        return dflt
}

DwmGetInt(hwnd, attr) {
    hr := DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", attr, "int*", &v := 0, "uint", 4, "int")
    return hr = 0 ? v : "hr=" Format("0x{:08X}", hr & 0xFFFFFFFF)
}

DwmSetInt(hwnd, attr, value) {
    hr := DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", attr, "int*", value, "uint", 4, "int")
    return Format("0x{:08X}", hr & 0xFFFFFFFF)
}

; GetWindowPlacement: showCmd + the restored ("normal") rect in workspace coordinates.
PlacementOf(hwnd) {
    wp := Buffer(44, 0), NumPut("uint", 44, wp)
    DllCall("GetWindowPlacement", "ptr", hwnd, "ptr", wp)
    l := NumGet(wp, 28, "int"), t := NumGet(wp, 32, "int"), r := NumGet(wp, 36, "int"), b := NumGet(wp, 40, "int")
    return {showCmd: NumGet(wp, 8, "uint"), flags: NumGet(wp, 4, "uint"), normal: l "," t " " (r - l) "x" (b - t)}
}

; Work area of the monitor a window is on (physical pixels when the thread is PMv2).
WorkAreaOf(hwnd := 0) {
    hmon := hwnd ? DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 2, "ptr")
                 : DllCall("MonitorFromPoint", "int64", 0, "uint", 1, "ptr")
    mi := Buffer(40, 0), NumPut("uint", 40, mi)
    DllCall("GetMonitorInfoW", "ptr", hmon, "ptr", mi)
    mon := {l: NumGet(mi, 4, "int"), t: NumGet(mi, 8, "int"), r: NumGet(mi, 12, "int"), b: NumGet(mi, 16, "int")}
    wa := {l: NumGet(mi, 20, "int"), t: NumGet(mi, 24, "int"), r: NumGet(mi, 28, "int"), b: NumGet(mi, 32, "int")}
    mon.w := mon.r - mon.l, mon.h := mon.b - mon.t, wa.w := wa.r - wa.l, wa.h := wa.b - wa.t
    return {mon: mon, wa: wa, hmon: hmon}
}

; Bring a window back to the plain floating state: not minimized, not maximized and (unless
; keepArranged) not "arranged" by Windows' own snap. WinGetMinMax is 0 for an arranged window, so
; only IsWindowArranged sees it; SW_RESTORE clears it and jumps the window back to its pre-snap rectangle.
EnsureRestored(hwnd, keepArranged := false) {
    mm := WinGetMinMax(hwnd)
    if mm != 0 {
        WinRestore(hwnd)
        WaitSettled(hwnd, 120, 2000)
        if WinGetMinMax(hwnd) != 0 {      ; minimized-from-maximized restores to maximized first
            WinRestore(hwnd)
            WaitSettled(hwnd, 120, 2000)
        }
    }
    if !keepArranged && IsArranged(hwnd) {
        WinRestore(hwnd)
        WaitSettled(hwnd, 120, 2000)
    }
}

IsArranged(hwnd) => DllCall("IsWindowArranged", "ptr", hwnd, "int")

; ---------------------------------------------------------------- the registry written by apps.ahk

RegistryPath() => "C:\ahk-gordon\run\windows.tsv"

; Returns an array of {kind, hwnd} for windows that still exist. `only` = array of kind names
; (prefix match with a trailing *), empty = all.
ReadRegistry(only := "") {
    out := []
    if !FileExist(RegistryPath())
        return out
    for line in StrSplit(FileRead(RegistryPath(), "UTF-8"), "`n", "`r") {
        p := StrSplit(line, "`t")
        if p.Length < 2 || !WinExist("ahk_id " p[2])
            continue
        if only && only.Length {
            hit := false
            for k in only
                if p[1] = k || (SubStr(k, -1) = "*" && InStr(p[1], SubStr(k, 1, -1)) = 1)
                    hit := true
            if !hit
                continue
        }
        out.Push({kind: p[1], hwnd: Integer(p[2])})
    }
    return out
}

; ---------------------------------------------------------------- screen pixels

; Grab a screen region into memory. Returns {x,y,w,h,buf}; Px(g, sx, sy) reads 0xRRGGBB at screen coords.
ScreenGrab(x, y, w, h) {
    hdc := DllCall("GetDC", "ptr", 0, "ptr")
    mdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    bi := Buffer(40, 0)
    NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, bi)
    hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
    old := DllCall("SelectObject", "ptr", mdc, "ptr", hbm, "ptr")
    DllCall("BitBlt", "ptr", mdc, "int", 0, "int", 0, "int", w, "int", h, "ptr", hdc, "int", x, "int", y, "uint", 0x00CC0020)
    buf := Buffer(w * h * 4)
    DllCall("RtlMoveMemory", "ptr", buf, "ptr", bits, "uptr", w * h * 4)
    DllCall("SelectObject", "ptr", mdc, "ptr", old)
    DllCall("DeleteObject", "ptr", hbm), DllCall("DeleteDC", "ptr", mdc), DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
    return {x: x, y: y, w: w, h: h, buf: buf}
}

Px(g, sx, sy) {
    x := sx - g.x, y := sy - g.y
    if x < 0 || y < 0 || x >= g.w || y >= g.h
        return -1
    return NumGet(g.buf, (y * g.w + x) * 4, "uint") & 0xFFFFFF
}

; Save a screen region as PNG (GDI+). Same pixels as `winvm screenshot`, taken at this instant.
SaveScreenPng(path, x := 0, y := 0, w := 0, h := 0) {
    if !w
        w := DllCall("GetSystemMetrics", "int", 0), h := DllCall("GetSystemMetrics", "int", 1)
    hdc := DllCall("GetDC", "ptr", 0, "ptr")
    mdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    hbm := DllCall("CreateCompatibleBitmap", "ptr", hdc, "int", w, "int", h, "ptr")
    old := DllCall("SelectObject", "ptr", mdc, "ptr", hbm, "ptr")
    DllCall("BitBlt", "ptr", mdc, "int", 0, "int", 0, "int", w, "int", h, "ptr", hdc, "int", x, "int", y, "uint", 0x00CC0020)
    DllCall("SelectObject", "ptr", mdc, "ptr", old)
    DllCall("LoadLibrary", "str", "gdiplus", "ptr")
    si := Buffer(24, 0), NumPut("uint", 1, si)
    DllCall("gdiplus\GdiplusStartup", "ptr*", &tok := 0, "ptr", si, "ptr", 0)
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", hbm, "ptr", 0, "ptr*", &bmp := 0)
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "ptr", clsid)
    try FileDelete(path)
    st := DllCall("gdiplus\GdipSaveImageToFile", "ptr", bmp, "wstr", path, "ptr", clsid, "ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bmp)
    DllCall("gdiplus\GdiplusShutdown", "ptr", tok)
    DllCall("DeleteObject", "ptr", hbm), DllCall("DeleteDC", "ptr", mdc), DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
    return st = 0
}

; ---------------------------------------------------------------- output

; Print one JSON line on stdout (what `test/vm.sh run` shows).
Out(v) => FileAppend(J(v) "`n", "*", "UTF-8-RAW")
Say(s) => FileAppend(s "`n", "*", "UTF-8-RAW")

J(v) {
    if v is Map {
        s := ""
        for k, x in v
            s .= (s = "" ? "" : ",") '"' k '":' J(x)
        return "{" s "}"
    }
    if v is Array {
        s := ""
        for x in v
            s .= (s = "" ? "" : ",") J(x)
        return "[" s "]"
    }
    if IsObject(v) {
        s := ""
        for k, x in v.OwnProps()
            s .= (s = "" ? "" : ",") '"' k '":' J(x)
        return "{" s "}"
    }
    if v is Number
        return String(v)
    v := StrReplace(v, "\", "\\")
    v := StrReplace(v, '"', '\"')
    v := StrReplace(v, "`n", "\n")
    v := StrReplace(v, "`r", "\r")
    v := StrReplace(v, "`t", "\t")
    return '"' v '"'
}

; ---------------------------------------------------------------- the loud backdrop

; A borderless window in a loud colour covering the work area of the primary monitor. Raise the windows under test above
; it and every pixel that still shows the backdrop is desktop showing through: a gap, or a rounded corner.
; One colour is not proof: apps do contain dark magenta pixels (icons, text), and a neighbour's drop
; shadow darkens the backdrop. So the dependable test grabs the screen twice, backdrop magenta then
; green, and calls a pixel desktop only when it is a magenta shade in the first grab AND a green shade
; in the second (IsDesktop). App pixels do not change between the grabs; desktop pixels do.
; The backdrop belongs to the calling script and disappears when it exits. Returns its hwnd.
BACKDROP_TITLE := "ahkg-backdrop"
BACKDROP_MAGENTA := "FF00FF"
BACKDROP_GREEN := "00FF00"

EnsureBackdrop(color := "") {
    static own := 0
    if !own {
        ; the work area, not the whole monitor: a window covering the monitor counts as a full-screen
        ; app and Windows drops the taskbar behind it (measured)
        wa := WorkAreaOf().wa
        own := Gui("-Caption +ToolWindow -DPIScale +E0x08000000", BACKDROP_TITLE)     ; WS_EX_NOACTIVATE
        own.BackColor := color = "" ? BACKDROP_MAGENTA : color
        own.Show("x" wa.l " y" wa.t " w" wa.w " h" wa.h " NoActivate")
        WinMove(wa.l, wa.t, wa.w, wa.h, own.Hwnd)
    } else if color != "" && own.BackColor != color {
        own.BackColor := color
        WinRedraw(own.Hwnd)
    }
    return own.Hwnd
}

; Grab a screen rectangle twice, over a magenta and then a green backdrop. Returns {m, g}: two ScreenGrab
; results. The backdrop is left magenta. `wait` = ms to let DWM present the new colour.
GrabBothBackdrops(x, y, w, h, wait := 250) {
    EnsureBackdrop(BACKDROP_MAGENTA)
    Sleep(wait)
    m := ScreenGrab(x, y, w, h)
    EnsureBackdrop(BACKDROP_GREEN)
    Sleep(wait)
    g := ScreenGrab(x, y, w, h)
    EnsureBackdrop(BACKDROP_MAGENTA)
    return {m: m, g: g}
}

; Desktop pixel = magenta shade over the magenta backdrop and green shade over the green one.
IsDesktop(rgbOverMagenta, rgbOverGreen) => IsBackdrop(rgbOverMagenta) && IsGreenShade(rgbOverGreen)

IsGreenShade(rgb) {
    if rgb < 0
        return false
    r := (rgb >> 16) & 255, g := (rgb >> 8) & 255, b := rgb & 255
    return r <= 20 && b <= 20 && g >= 40
}

; Put the backdrop above every normal window, then the given windows above the backdrop (last = top).
; A background process cannot reliably raise a window with HWND_TOP (measured: the backdrop stayed
; below other apps), so each window is made topmost and then not-topmost again, which leaves it at
; the top of the normal band without activating it. Windows that already are topmost are left alone.
RaiseOverBackdrop(hwnds, activateLast := true) {
    bd := EnsureBackdrop()
    ToTop(bd)
    for h in hwnds
        ToTop(h)
    if activateLast && hwnds.Length {
        try WinActivate(hwnds[hwnds.Length])
        try WinWaitActive(hwnds[hwnds.Length], , 1)
    }
    return bd
}

ToTop(hwnd) {
    static flags := 0x0013            ; SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE
    if WinGetExStyle(hwnd) & 0x8      ; WS_EX_TOPMOST already
        return
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", flags)   ; HWND_TOPMOST
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", -2, "int", 0, "int", 0, "int", 0, "int", 0, "uint", flags)   ; HWND_NOTOPMOST
}

; Is this 0xRRGGBB the magenta backdrop, possibly darkened by a neighbour's drop shadow?
; A shadow is black blended over magenta, so red and blue stay equal and green stays near zero.
IsBackdrop(rgb) {
    if rgb < 0
        return false
    r := (rgb >> 16) & 255, g := (rgb >> 8) & 255, b := rgb & 255
    return g <= 20 && Abs(r - b) <= 12 && r >= 40
}
