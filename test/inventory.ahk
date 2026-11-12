#Requires AutoHotkey v2.0
; inventory.ahk -- print what the display looks like to AutoHotkey: resolution, DPI, work area,
; taskbar, system metrics, and (with the "windows" argument) every visible top-level window.
;   test/vm.sh run inventory.ahk [windows] [raw]
; "raw" skips the Per-Monitor-V2 switch, to see what a stock AutoHotkey v2 script sees.
PROBE_DPI_CONTEXT := 0
for a in A_Args
    if a = "raw"
        PROBE_RAW := true
#Include lib\winprobe.ahk

ctx0 := DllCall("GetThreadDpiAwarenessContext", "ptr")
aw0 := DllCall("GetAwarenessFromDpiAwarenessContext", "ptr", ctx0, "int")
dpiCtx0 := DllCall("GetDpiFromDpiAwarenessContext", "ptr", ctx0, "uint")
stock := {awareness: aw0, ctxDpi: dpiCtx0, A_ScreenDPI: A_ScreenDPI, A_ScreenWidth: A_ScreenWidth
    , A_ScreenHeight: A_ScreenHeight, dpiForSystem: DllCall("GetDpiForSystem", "uint")}
MonitorGetWorkArea(1, &l, &t, &r, &b)
stock.workArea := l "," t " " (r - l) "x" (b - t)
tb := WinExist("ahk_class Shell_TrayWnd")
stock.taskbarRect := RectStr(RectOf(tb))
Out({stock_ahk_v2_context: stock})

if !IsSet(PROBE_RAW)
    DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")

info := {}
info.ahk := A_AhkVersion
info.os := A_OSVersion
info.admin := A_IsAdmin
info.monitorCount := MonitorGetCount()
wa := WorkAreaOf()
info.monitor := RectStr(wa.mon), info.workArea := RectStr(wa.wa)
DllCall("shcore\GetDpiForMonitor", "ptr", wa.hmon, "int", 0, "uint*", &dx := 0, "uint*", &dy := 0)
info.monitorDpi := dx
info.scalePercent := Round(dx / 96 * 100)
info.taskbar := {rect: RectStr(RectOf(tb)), frame: RectStr(FrameOf(tb)), class: "Shell_TrayWnd"
    , style: Format("0x{:08X}", WinGetStyle(tb)), exstyle: Format("0x{:08X}", WinGetExStyle(tb))}
m := {}
for name, idx in Map("CXSCREEN", 0, "CYSCREEN", 1, "CYCAPTION", 4, "CXBORDER", 5, "CXFIXEDFRAME", 7, "CYFIXEDFRAME", 8
    , "CXMIN", 28, "CYMIN", 29, "CXSIZEFRAME", 32, "CYSIZEFRAME", 33, "CXMINTRACK", 34, "CYMINTRACK", 35
    , "CXEDGE", 45, "CYSMCAPTION", 51, "CXPADDEDBORDER", 92)
    m.%name% := DllCall("GetSystemMetrics", "int", idx, "int")
info.metrics := m
info.metricsForDpi := {dpi: dx
    , CXSIZEFRAME: DllCall("GetSystemMetricsForDpi", "int", 32, "uint", dx, "int")
    , CXPADDEDBORDER: DllCall("GetSystemMetricsForDpi", "int", 92, "uint", dx, "int")
    , CXFIXEDFRAME: DllCall("GetSystemMetricsForDpi", "int", 7, "uint", dx, "int")
    , CYCAPTION: DllCall("GetSystemMetricsForDpi", "int", 4, "uint", dx, "int")}
DllCall("SystemParametersInfoW", "uint", 0x1024, "uint", 0, "int*", &shadow := 0, "uint", 0)
info.dropShadow := shadow
DllCall("dwmapi\DwmIsCompositionEnabled", "int*", &comp := 0)
info.dwmComposition := comp
info.wallpaper := RegRead("HKCU\Control Panel\Desktop", "WallPaper", "")
info.desktopColor := RegRead("HKCU\Control Panel\Colors", "Background", "")
info.appsLightTheme := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", "?")
info.snapAssist := RegRead("HKCU\Control Panel\Desktop", "WindowArrangementActive", "?")
info.minAnimate := RegRead("HKCU\Control Panel\Desktop\WindowMetrics", "MinAnimate", "?")
Out({display: info})

for a in A_Args
    if a = "windows" {
        for hwnd in WinGetList() {
            f := WinFacts(hwnd)
            if !f.rect || (f.rect.w = 0 && f.rect.h = 0)
                continue
            Out({win: {hwnd: Format("0x{:X}", hwnd), class: f.class, exe: f.exe, title: SubStr(f.title, 1, 50)
                , style: f.style, exstyle: f.exstyle, flags: StyleFlags(hwnd), rect: RectStr(f.rect)
                , frame: RectStr(f.frame), insets: InsStr(f.insets), cloaked: f.cloaked, dpi: f.dpi, aw: f.awareness}})
        }
    }
