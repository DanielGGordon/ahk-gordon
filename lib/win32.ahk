#Requires AutoHotkey v2.0
; win32.ahk -- rectangles and Win32 wrappers with no snapping policy. Reusable by any feature.
;
; Vocabulary (physical pixels when the calling thread is per-monitor aware, see InPhysicalPixels):
;   rect   GetWindowRect: what WinMove / WinGetPos see; includes the invisible resize borders
;   frame  DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS = 9): what the user sees
;   insets rect minus frame per side, {l, t, r, b}; positive = invisible border on that side
; Every rectangle is {l, t, r, b, w, h} with right and bottom exclusive.
;
; Nothing here uses WinMove, WinGetPos or any other AutoHotkey window command: those sleep A_WinDelay.
#DllLoad "dwmapi"

class Win32 {
    ; ------------------------------------------------------------ rectangles

    static LTRB(l, t, r, b) => {l: l, t: t, r: r, b: b, w: r - l, h: b - t}

    static RectFromBuf(buf, off := 0) => Win32.LTRB(NumGet(buf, off, "int"), NumGet(buf, off + 4, "int")
        , NumGet(buf, off + 8, "int"), NumGet(buf, off + 12, "int"))

    static RectEq(a, b) => IsObject(a) && IsObject(b) && a.l = b.l && a.t = b.t && a.r = b.r && a.b = b.b

    static RectStr(r) => IsObject(r) ? r.l "," r.t " " r.w "x" r.h : "none"

    ; GetWindowRect, or 0
    static Rect(hwnd) {
        rc := Buffer(16, 0)
        if !DllCall("GetWindowRect", "ptr", hwnd, "ptr", rc)
            return 0
        return Win32.RectFromBuf(rc)
    }

    ; DWM extended frame bounds, or 0 (no DWM frame: the call failed)
    static Frame(hwnd) {
        rc := Buffer(16, 0)
        if DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", rc, "uint", 16, "int") != 0
            return 0
        return Win32.RectFromBuf(rc)
    }

    ; rect minus frame per side; all zero when either is missing
    static Insets(rect, frame) {
        if !IsObject(rect) || !IsObject(frame)
            return {l: 0, t: 0, r: 0, b: 0}
        return {l: frame.l - rect.l, t: frame.t - rect.t, r: rect.r - frame.r, b: rect.b - frame.b}
    }

    static InsetsOf(hwnd) => Win32.Insets(Win32.Rect(hwnd), Win32.Frame(hwnd))

    static InsetsEq(a, b) => a.l = b.l && a.t = b.t && a.r = b.r && a.b = b.b

    ; ------------------------------------------------------------ window facts

    static Style(hwnd) => DllCall("GetWindowLongPtrW", "ptr", hwnd, "int", -16, "ptr")
    static ExStyle(hwnd) => DllCall("GetWindowLongPtrW", "ptr", hwnd, "int", -20, "ptr")
    static IsWindow(hwnd) => hwnd && DllCall("IsWindow", "ptr", hwnd, "int")
    static IsIconic(hwnd) => DllCall("IsIconic", "ptr", hwnd, "int")
    static IsZoomed(hwnd) => DllCall("IsZoomed", "ptr", hwnd, "int")

    ; Windows' own snap state (Windows 10 1903 and later); 0 where the function does not exist
    static IsArranged(hwnd) {
        try
            return DllCall("IsWindowArranged", "ptr", hwnd, "int")
        catch
            return 0
    }

    static ClassName(hwnd) {
        buf := Buffer(512, 0)
        n := DllCall("GetClassNameW", "ptr", hwnd, "ptr", buf, "int", 256, "int")
        return n ? StrGet(buf, n, "UTF-16") : ""
    }

    static WindowDpi(hwnd) => DllCall("GetDpiForWindow", "ptr", hwnd, "uint")

    ; ------------------------------------------------------------ monitors

    static MonitorOfWindow(hwnd) => DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 2, "ptr")     ; MONITOR_DEFAULTTONEAREST

    static MonitorOfPoint(x, y) => DllCall("MonitorFromPoint", "int64", (y << 32) | (x & 0xFFFFFFFF), "uint", 2, "ptr")

    ; {hmon, mon, work}: rcMonitor and rcWork of a monitor handle
    static MonitorInfo(hmon) {
        mi := Buffer(40, 0)
        NumPut("uint", 40, mi)
        DllCall("GetMonitorInfoW", "ptr", hmon, "ptr", mi)
        return {hmon: hmon, mon: Win32.RectFromBuf(mi, 4), work: Win32.RectFromBuf(mi, 20)}
    }

    ; AutoHotkey monitor number -> MonitorInfo. Throws ValueError for a monitor that does not exist.
    static MonitorByNumber(n) {
        try
            MonitorGet(n, &l, &t, &r, &b)
        catch
            throw ValueError("no monitor " n, -2)
        return Win32.MonitorInfo(Win32.MonitorOfPoint((l + r) // 2, (t + b) // 2))
    }

    static MonitorDpi(hmon) {
        dx := 0, dy := 0
        DllCall("shcore\GetDpiForMonitor", "ptr", hmon, "int", 0, "uint*", &dx, "uint*", &dy)
        return dx
    }

    ; the monitor a rectangle is on (most area; nearest when on none)
    static MonitorOfRect(rect) {
        rc := Buffer(16, 0)
        NumPut("int", rect.l, "int", rect.t, "int", rect.r, "int", rect.b, rc)
        return DllCall("MonitorFromRect", "ptr", rc, "uint", 2, "ptr")              ; MONITOR_DEFAULTTONEAREST
    }

    ; Every monitor, sorted by left edge, then top edge: [{hmon, name, id, primary, mon, work, dpi}]. name is
    ; the GDI device name (\\.\DISPLAY1, may be renumbered after docking), id the monitor's hardware interface
    ; path (EnumDisplayDevicesW with EDD_GET_DEVICE_INTERFACE_NAME; "" when Windows gives none).
    static Monitors() {
        static cb := CallbackCreate((hmon, hdc, prc, lp) => (ObjFromPtrAddRef(lp).Push(hmon), 1), "F", 4)
        hs := []
        DllCall("EnumDisplayMonitors", "ptr", 0, "ptr", 0, "ptr", cb, "ptr", ObjPtr(hs))
        out := []
        for hmon in hs {
            mi := Buffer(104, 0)                                                    ; MONITORINFOEXW
            NumPut("uint", 104, mi)
            if !DllCall("GetMonitorInfoW", "ptr", hmon, "ptr", mi)
                continue
            name := StrGet(mi.Ptr + 40, 32, "UTF-16")
            dd := Buffer(840, 0)                                                    ; DISPLAY_DEVICEW
            NumPut("uint", 840, dd)
            id := DllCall("EnumDisplayDevicesW", "str", name, "uint", 0, "ptr", dd, "uint", 1) ? StrGet(dd.Ptr + 328, 128, "UTF-16") : ""
            out.Push({hmon: hmon, name: name, id: id, primary: NumGet(mi, 36, "uint") & 1
                , mon: Win32.RectFromBuf(mi, 4), work: Win32.RectFromBuf(mi, 20), dpi: Win32.MonitorDpi(hmon)})
        }
        ; insertion sort: a handful of monitors
        loop out.Length - 1 {
            i := A_Index + 1, v := out[i], k := i - 1
            while k >= 1 && (out[k].mon.l > v.mon.l || out[k].mon.l = v.mon.l && out[k].mon.t > v.mon.t)
                out[k + 1] := out[k], k--
            out[k + 1] := v
        }
        return out
    }

    ; ------------------------------------------------------------ placement and positioning

    ; WINDOWPLACEMENT (44 bytes): flags @4, showCmd @8, rcNormalPosition @28 (workspace coordinates)
    static GetPlacement(hwnd) {
        wp := Buffer(44, 0)
        NumPut("uint", 44, wp)
        DllCall("GetWindowPlacement", "ptr", hwnd, "ptr", wp)
        return wp
    }

    static SetPlacement(hwnd, wp) => DllCall("SetWindowPlacement", "ptr", hwnd, "ptr", wp, "int")

    ; SetWindowPos without z-order; returns the BOOL result. A_LastError holds the error on failure.
    static SetPos(hwnd, x, y, w, h, flags) => DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", x, "int", y
        , "int", w, "int", h, "uint", flags, "int")

    ; ------------------------------------------------------------ DWM attributes

    ; returns the HRESULT (0 = S_OK); the value goes to `value`
    static DwmGetInt(hwnd, attr, &value) {
        value := 0
        return DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", attr, "int*", &value, "uint", 4, "int")
    }

    static DwmSetInt(hwnd, attr, value) => DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", attr
        , "int*", value, "uint", 4, "int")

    ; ------------------------------------------------------------ time and DPI context

    ; milliseconds from QueryPerformanceCounter, fractional
    static QPC() {
        static freq := 0
        if !freq
            DllCall("QueryPerformanceFrequency", "int64*", &freq)
        DllCall("QueryPerformanceCounter", "int64*", &c := 0)
        return c * 1000 / freq
    }

    ; Switch the calling thread to per-monitor-v2 awareness (per-monitor where v2 is missing) and
    ; return the previous context for LeavePhysical. In this context GetWindowRect, the DWM frame,
    ; the monitor rectangles and SetWindowPos all share one space of physical pixels.
    static EnterPhysical() {
        old := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
        if !old
            old := DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")
        return old
    }

    static LeavePhysical(old) {
        if old
            DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
    }

    ; run fn() in physical pixels and return its result
    static InPhysicalPixels(fn) {
        old := Win32.EnterPhysical()
        try
            return fn()
        finally
            Win32.LeavePhysical(old)
    }
}
