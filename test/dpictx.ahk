#Requires AutoHotkey v2.0
; dpictx.ahk -- what the calling thread's DPI awareness does to the two rectangles and to a move.
;
;   test/vm.sh run dpictx.ahk [kind ...]
;
; For each window and each thread context (stock = what AutoHotkey v2 starts with, unaware = -1,
; per-monitor-v2 = -4): GetWindowRect, the DWM frame, the insets computed from them, and where the
; frame really lands (read back under per-monitor-v2, physical pixels) after a compensated WinMove to
; a physical target computed in that context. Only meaningful at a scale other than 100%.
PROBE_DPI_CONTEXT := 0
#Include lib\winprobe.ahk

only := []
for a in A_Args
    only.Push(a)
stock := DllCall("GetThreadDpiAwarenessContext", "ptr")
Out({stockAwareness: DllCall("GetAwarenessFromDpiAwarenessContext", "ptr", stock, "int")
    , stockContextDpi: DllCall("GetDpiFromDpiAwarenessContext", "ptr", stock, "uint")
    , dpiForSystem: DllCall("GetDpiForSystem", "uint"), A_ScreenDPI: A_ScreenDPI, A_ScreenWidth: A_ScreenWidth})

DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
WA := WorkAreaOf().wa
T := MkRect(WA.l + 300, WA.t + 150, 900, 600)
DllCall("SetThreadDpiAwarenessContext", "ptr", stock, "ptr")

for e in ReadRegistry(only) {
    hwnd := e.hwnd
    DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
    EnsureRestored(hwnd)
    MoveFrame(hwnd, T.l - 100, T.t - 50, T.w, T.h)
    o := {kind: e.kind, windowDpi: DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
        , windowAwareness: DllCall("GetAwarenessFromDpiAwarenessContext", "ptr", DllCall("GetWindowDpiAwarenessContext", "ptr", hwnd, "ptr"), "int")}
    for name, ctx in Map("1-stock", stock, "2-unaware", -1, "3-pmv2", -4) {
        DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
        MoveFrame(hwnd, T.l - 100, T.t - 50, T.w, T.h)
        DllCall("SetThreadDpiAwarenessContext", "ptr", ctx, "ptr")
        r := RectOf(hwnd), f := FrameOf(hwnd), ins := InsetsOf(hwnd)
        WinGetPos(&wx, &wy, &ww, &wh, hwnd)
        MoveFrameOnce(hwnd, T.l, T.t, T.w, T.h)             ; compensated with this context's own numbers
        Sleep(150)
        DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
        got := FrameOf(hwnd)
        o.%name% := {rect: RectStr(r), winGetPos: wx "," wy " " ww "x" wh, frame: RectStr(f), insets: InsStr(ins)
            , landedErr: InsStr(RectErr(got, T)), landedOk: RectEq(got, T)}
    }
    Out(o)
}
DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
ExitApp(0)
