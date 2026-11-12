#Requires AutoHotkey v2.0
; desktop.ahk -- make the real desktop a solid loud colour (no wallpaper, no icons), and put it back.
;
;   test/vm.sh run desktop.ahk loud        wallpaper off, desktop colour magenta, desktop icons hidden
;   test/vm.sh run desktop.ahk restore     wallpaper, colour and icons back as they were
;   test/vm.sh run desktop.ahk status
;
; The original wallpaper path and colour are saved in C:\ahk-gordon\run\desktop.saved on the first
; "loud" and survive a crash of the test. SetSysColors lasts until sign-out; the wallpaper change is
; written to the user profile, so always run "restore".
; For most tests the backdrop window (lib\winprobe.ahk EnsureBackdrop, backdrop.ahk) is the better
; tool: it also hides unrelated windows. Use this when the real desktop must be what shows through.
#Include lib\winprobe.ahk

SAVED := "C:\ahk-gordon\run\desktop.saved"
mode := A_Args.Length ? A_Args[1] : "status"

switch mode {
    case "loud":
        DirCreate("C:\ahk-gordon\run")
        if !FileExist(SAVED)
            FileAppend(CurrentWallpaper() "`n" DllCall("GetSysColor", "int", 1, "uint") "`n", SAVED, "UTF-8-RAW")
        SetWallpaper("")
        SetDesktopColor(0xFF00FF)        ; COLORREF is 0x00BBGGRR; magenta reads the same both ways
        ShowIcons(false)
    case "restore":
        if FileExist(SAVED) {
            p := StrSplit(FileRead(SAVED, "UTF-8"), "`n", "`r")
            SetDesktopColor(Integer(p[2]))
            SetWallpaper(p[1])
            FileDelete(SAVED)
        }
        ShowIcons(true)
}
Sleep(300)
Out({desktop: mode, wallpaper: CurrentWallpaper(), color: Format("0x{:06X}", DllCall("GetSysColor", "int", 1, "uint"))
    , iconsVisible: IconsVisible(), savedFile: FileExist(SAVED) ? 1 : 0})
ExitApp(0)

CurrentWallpaper() {
    buf := Buffer(1040, 0)
    DllCall("SystemParametersInfoW", "uint", 0x73, "uint", 520, "ptr", buf, "uint", 0)     ; SPI_GETDESKWALLPAPER
    return StrGet(buf)
}
SetWallpaper(path) => DllCall("SystemParametersInfoW", "uint", 0x14, "uint", 0, "str", path, "uint", 3)   ; SPI_SETDESKWALLPAPER
SetDesktopColor(colorref) => DllCall("SetSysColors", "int", 1, "int*", 1, "uint*", colorref)             ; COLOR_DESKTOP

IconList() {
    DetectHiddenWindows(true)
    for cls in ["Progman", "WorkerW"]
        for hwnd in WinGetList("ahk_class " cls)
            if def := DllCall("FindWindowExW", "ptr", hwnd, "ptr", 0, "str", "SHELLDLL_DefView", "ptr", 0, "ptr")
                return DllCall("FindWindowExW", "ptr", def, "ptr", 0, "str", "SysListView32", "ptr", 0, "ptr")
    return 0
}
ShowIcons(show) {
    if lv := IconList()
        DllCall("ShowWindow", "ptr", lv, "int", show ? 8 : 0)       ; SW_SHOWNA : SW_HIDE
}
IconsVisible() => (lv := IconList()) ? DllCall("IsWindowVisible", "ptr", lv) : -1
