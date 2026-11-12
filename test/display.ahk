#Requires AutoHotkey v2.0
; display.ahk -- change the VM's resolution and DPI scale from the desktop session, and put them back.
;
;   test/vm.sh run display.ahk status            resolution, scale, work area
;   test/vm.sh run display.ahk modes             every resolution the display driver offers
;   test/vm.sh run display.ahk set 1366x768      switch resolution (saved in the user profile)
;   test/vm.sh run display.ahk scale 125         switch DPI scale (100 125 150 175 200 ...), takes effect at once
;
; Resolution: ChangeDisplaySettingsExW with CDS_UPDATEREGISTRY.
; Scale: SystemParametersInfo(SPI_SETLOGICALDPIOVERRIDE = 0x9F), the call the Settings app makes. It is
; undocumented; the value is a step count relative to the scale Windows recommends for the monitor.
; Running apps are not restarted: per-monitor-aware apps get WM_DPICHANGED and resize themselves,
; system-aware and unaware apps are bitmap-stretched until they restart. Close and reopen the test
; windows (apps.ahk close / open) after a scale change. Always return to the original values afterwards.
#Include lib\winprobe.ahk

STEPS := [100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500]
mode := A_Args.Length ? A_Args[1] : "status"

switch mode {
    case "modes":
        seen := Map(), list := ""
        dm := Buffer(220, 0)
        NumPut("ushort", 220, dm, 68)
        i := 0
        while DllCall("EnumDisplaySettingsW", "ptr", 0, "uint", i++, "ptr", dm) {
            k := NumGet(dm, 172, "uint") "x" NumGet(dm, 176, "uint")
            if !seen.Has(k)
                seen[k] := 1, list .= (list = "" ? "" : " ") k
        }
        Out({modes: list})
    case "set":
        if A_Args.Length < 2 || !RegExMatch(A_Args[2], "^(\d+)x(\d+)$", &m) {
            Say("usage: display.ahk set WIDTHxHEIGHT")
            ExitApp(2)
        }
        dm := Buffer(220, 0)
        NumPut("ushort", 220, dm, 68)
        NumPut("uint", 0x80000 | 0x100000, dm, 72)          ; DM_PELSWIDTH | DM_PELSHEIGHT
        NumPut("uint", Integer(m[1]), dm, 172), NumPut("uint", Integer(m[2]), dm, 176)
        rc := DllCall("ChangeDisplaySettingsExW", "ptr", 0, "ptr", dm, "ptr", 0, "uint", 1, "ptr", 0, "int")
        Out({set: A_Args[2], result: rc, meaning: rc = 0 ? "ok" : rc = -2 ? "mode not supported" : "failed"})
        Sleep(1500)
    case "scale":
        want := Integer(A_Args[2])
        ; SPI_GETLOGICALDPIOVERRIDE returns minus the (0-based) index of the step Windows recommends
        DllCall("SystemParametersInfoW", "uint", 0x9E, "uint", 0, "int*", &cur := 0, "uint", 0)
        recIdx := -cur + 1, wantIdx := 0
        for i, v in STEPS
            if v = want
                wantIdx := i
        if !wantIdx || recIdx < 1 || recIdx > STEPS.Length {
            Say("scale must be one of 100 125 150 175 200 ... (override query returned " cur ")")
            ExitApp(2)
        }
        ; SPI_SETLOGICALDPIOVERRIDE takes the step count relative to the recommended step
        ok := DllCall("SystemParametersInfoW", "uint", 0x9F, "uint", wantIdx - recIdx, "ptr", 0, "uint", 1)
        Out({scale: want, recommendedPercent: STEPS[recIdx], relativeSteps: wantIdx - recIdx, ok: ok})
        Sleep(2500)
}

wa := WorkAreaOf()
DllCall("shcore\GetDpiForMonitor", "ptr", wa.hmon, "int", 0, "uint*", &dx := 0, "uint*", &dy := 0)
tb := WinExist("ahk_class Shell_TrayWnd")
Out({monitor: RectStr(wa.mon), workArea: RectStr(wa.wa), monitorDpi: dx, scalePercent: Round(dx / 96 * 100)
    , taskbar: tb ? RectStr(RectOf(tb)) : "", widthMod3: Mod(wa.wa.w, 3), widthMod6: Mod(wa.wa.w, 6), widthMod4: Mod(wa.wa.w, 4)
    , heightMod2: Mod(wa.wa.h, 2), heightMod3: Mod(wa.wa.h, 3)})
ExitApp(0)
