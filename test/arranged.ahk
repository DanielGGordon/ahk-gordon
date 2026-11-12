#Requires AutoHotkey v2.0
; arranged.ahk -- Windows 11 marks a window it snapped itself (Win+Arrow, Snap Layouts, drag to an
; edge) as "arranged": IsWindowArranged() = 1, square corners, opaque border, and the pre-snap size
; kept in GetWindowPlacement. This script measures which calls clear that state.
;
;   test/vm.sh run arranged.ahk [kind ...]          default: gui-resize notepad edge explorer
;
; Per window and per method: snap with Win+Left, apply the method, report IsWindowArranged, the frame,
; the "normal" rectangle of GetWindowPlacement and whether a compensated move afterwards is exact.
#Include lib\winprobe.ahk

only := []
for a in A_Args
    only.Push(a)
if !only.Length
    only := ["gui-resize", "notepad", "edge", "explorer"]
WA := WorkAreaOf().wa
T := {x: WA.l + 240, y: WA.t + 90, w: 660, h: 440}

for e in ReadRegistry(only) {
    hwnd := e.hwnd
    for method in ["WinMove", "WinRestore", "SetWindowPlacement", "ShowNormal"] {
        EnsureRestored(hwnd)
        WinActivate(hwnd)
        WinWaitActive(hwnd, , 2)
        SendEvent("#{Left}")
        Sleep(900)
        SendEvent("{Esc}")
        Sleep(300)
        o := {kind: e.kind, method: method, snapped: St(hwnd)}
        switch method {
            case "WinMove":
                MoveFrameOnce(hwnd, T.x, T.y, T.w, T.h)
            case "WinRestore":
                WinRestore(hwnd)                                   ; ShowWindow(SW_RESTORE)
            case "ShowNormal":
                DllCall("ShowWindow", "ptr", hwnd, "int", 1)       ; SW_SHOWNORMAL
            case "SetWindowPlacement":
                ; showCmd SW_SHOWNORMAL with the target as the normal rectangle (workspace coordinates:
                ; relative to the work area origin, which is 0,0 here)
                ins := InsetsOf(hwnd)
                wp := Buffer(44, 0)
                NumPut("uint", 44, wp), NumPut("uint", 1, wp, 8)
                NumPut("int", -1, "int", -1, "int", -1, "int", -1, wp, 12)
                NumPut("int", T.x - ins.l - WA.l, "int", T.y - ins.t - WA.t
                    , "int", T.x + T.w + ins.r - WA.l, "int", T.y + T.h + ins.b - WA.t, wp, 28)
                DllCall("SetWindowPlacement", "ptr", hwnd, "ptr", wp)
        }
        WaitSettled(hwnd, 150, 2000)
        o.after := St(hwnd)
        m := MoveFrame(hwnd, T.x, T.y, T.w, T.h)
        o.thenMoveOk := m.ok, o.thenMove := St(hwnd)
        Out(o)
    }
    ; leave the window un-arranged
    WinRestore(hwnd)
    WaitSettled(hwnd, 150, 2000)
    MoveFrame(hwnd, T.x, T.y, T.w, T.h)
}
ExitApp(0)

St(hwnd) => {arranged: DllCall("IsWindowArranged", "ptr", hwnd, "int"), frame: RectStr(FrameOf(hwnd))
    , normal: PlacementOf(hwnd).normal, minmax: WinGetMinMax(hwnd)}
