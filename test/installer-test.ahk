#Requires AutoHotkey v2.0
#Include lib\winprobe.ahk
#Include ..\Install.ahk

CheckSetup(ok, what) {
    if !ok
        throw Error(what)
    FileAppend("PASS " what "`n", "*")
}

FocusSample(hwnd) {
    CoordMode("Mouse", "Screen")
    r := FrameOf(hwnd)
    Click(r.l+54, r.t+45)
    MouseMove(12, 12, 0)
    if !WinWaitActive(hwnd,, 2)
        throw Error("Sample could not get focus",, WinGetClass("A"))
}

InstallerTest() {
    SplitPath(A_ScriptDir,, &repo)
    root := repo "\out\Setup test " ProcessExist()
    DirCreate(root)
    oldClipboard := ClipboardAll()
    EnvSet("LOCALAPPDATA", root)
    EnvSet("TEMP", root)
    EnvSet("TMP", root)
    dest := root "\ahk-gordon\shortcuts", menu := root "\Start menu", startup := root "\Login.lnk"
    setup := ShortcutSetup(repo, dest, menu, startup)
    try {
        if WinActive("New notification ahk_exe ShellExperienceHost.exe")
            SendEvent("{Esc}")
        back := Gui("-Caption +ToolWindow")
        back.BackColor := "DCE8F5"
        back.Show("Maximize")
        g := setup.Show()
        CheckSetup(setup.AutoCheck.Value, "startup checks default on")
        for id, box in setup.Boxes
            CheckSetup(!box.Value, "initially off " id)
        for id in ["clipboard", "capture", "picker", "editor"]
            setup.Boxes[id].Value := 1
        WinMove(64, , , , g.Hwnd)
        FocusSample(g.Hwnd)
        Sleep(400)
        r := FrameOf(g.Hwnd)
        CheckSetup(SaveScreenPng(repo "\out\install.png", r.l-24, r.t-24, r.w+48, r.h+48), "setup screenshot")
        g.Destroy()
        back.Destroy()
        if A_Args.Length && A_Args[1] = "shots"
            return

        all := Map()
        for row in setup.Features {
            id := row[1], all[id] := true
            setup.Stage(root "\only-" id, Map(id, true))
            contents := FileRead(root "\only-" id "\main.ahk")
            CheckSetup(!InStr(contents, "lib\update") && !InStr(contents, "Script_Update")
                && !!InStr(contents, "clipboard-history.ahk") = (id = "clipboard")
                && !!InStr(contents, "capture\start.ahk") = (id = "capture"), "standalone selection " id)
        }
        pid := setup.Install(Map("picker", true, "editor", true), true, false, false)
        Sleep(600)
        FileGetShortcut(startup, &target, &dir, &args)
        CheckSetup(ProcessExist(pid) && target = A_AhkPath && dir = dest && args = '"' dest '\main.ahk"', "sign-in starts installed main")
        CheckSetup(FileExist(menu "\Choose scripts.lnk") && FileExist(menu "\Run shortcuts.lnk"), "Start menu entries")
        DetectHiddenWindows(false)
        Run('"' A_AhkPath '" "' dest '\Install.ahk"', dest,, &chooser)
        dlg := WinWait("ahk-gordon ahk_class AutoHotkeyGUI ahk_pid " chooser,, 3)
        CheckSetup(dlg && ControlGetChecked("Visual layout picker", dlg), "installed chooser opens with picker checked")
        WinClose(dlg)
        CheckSetup(!ProcessWaitClose(chooser, 2), "close chooser without applying")
        keys := dest "\hotkeys.ahk"
        CheckSetup(!InStr(FileRead(keys), "SnapBindHotkeys"), "picker without snap shortcuts")
        current := FileRead(keys)
        FileOpen(keys, "w", "UTF-8").Write(StrReplace(current, 'SnapPickerKey := "Space"', 'SnapPickerKey := "F9"'))
        FileAppend("sample", dest "\saved-arrangements.ini")
        managed := ShortcutSetup(dest, dest, menu, startup)
        g := managed.Show()
        CheckSetup(!managed.AutoCheck.Value, "startup check preference retained")
        CheckSetup(managed.Boxes["picker"].Value && !managed.Boxes["capture"].Value && managed.SignIn.Value, "reopens existing choices")
        g.Destroy()
        next := managed.Install(Map("capture", true), false)
        Sleep(750)
        DetectHiddenWindows(true)
        child := WinExist(dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey")
        CheckSetup(!ProcessExist(pid) && ProcessExist(next) && child && !FileExist(startup), "reconfigure and launch managed ScreenSnappy")
        CheckSetup(!InStr(FileRead(keys), "SnapPickerKey"), "disabled picker removed")
        sample := Gui(, "Sample")
        sample.SetFont("s20", "Segoe UI")
        sample.AddText("x30 y30", "Project notes")
        sample.Show("w420 h200")
        DetectHiddenWindows(false)
        Sleep(350)
        if WinActive("New notification ahk_exe ShellExperienceHost.exe")
            SendEvent("{Esc}")
        FocusSample(sample.Hwnd)
        CheckSetup(WinWaitActive(sample.Hwnd,, 2), "sample window active")
        Sleep(300)
        SendLevel(1)
        SetKeyDelay(35, 35)
        SendEvent("{LAlt down}{PrintScreen}{LAlt up}")
        DetectHiddenWindows(true)
        editor := WinWait("ahk_class AutoHotkeyGUI ahk_pid " WinGetPID(child),, 3)
        CheckSetup(editor, "Alt+PrintScreen opens editor")
        Sleep(350)
        FocusSample(editor)
        SendEvent("{Esc}")
        Sleep(600)
        CheckSetup(DllCall("IsClipboardFormatAvailable", "uint", 8) && FileExist(root "\ScreenSnappy\*.png"), "capture placed on clipboard and in history")
        flag := DllCall("RegisterClipboardFormat", "str", "CanUploadToCloudClipboard", "uint")
        CheckSetup(DllCall("IsClipboardFormatAvailable", "uint", flag), "capture marked for local use")
        full := setup.Install(all, false)
        Sleep(850)
        CheckSetup(ProcessExist(full) && !ProcessExist(next) && !WinExist(child), "full selection replaces previous processes")
        CheckSetup(InStr(FileRead(keys), 'SnapPickerKey := "F9"') && FileRead(dest "\saved-arrangements.ini") = "sample", "custom shortcut and saved data retained")
        ; Unpinned clips survive the restart of an update or a new selection.
        A_Clipboard := "kept through the restart"
        Sleep(400)
        A_Clipboard := "something newer"
        Sleep(400)
        full := setup.Install(all, false, true)
        targetEdit := sample.AddEdit("x20 y105 w360 h60 +Multi")
        FocusSample(sample.Hwnd)
        targetEdit.Focus()
        SendEvent("#v")
        CheckSetup(WinWaitActive("Clipboard history ahk_class AutoHotkeyGUI ahk_pid " full,, 3), "Win+V after an update")
        SendEvent("kept through")
        Sleep(300)
        SendEvent("{Enter}")
        Sleep(500)
        CheckSetup(targetEdit.Value = "kept through the restart", "update keeps unpinned clips")
        CheckSetup(!FileExist(root "\ahk-gordon\clipboard-restart.dat"), "no clipboard file left after the update")
        targetEdit.Value := ""
        ; Capture and paste across the two installed features, without touching the real pin folder.
        FocusSample(sample.Hwnd)
        targetEdit.Focus()
        SendEvent("!{PrintScreen}")
        capture := WinWait(dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey",, 2)
        editor := WinWait("ahk_class AutoHotkeyGUI ahk_pid " WinGetPID(capture),, 3)
        CheckSetup(editor, "editor in full selection")
        Sleep(350)
        FocusSample(editor)
        SendEvent("{Esc}")
        CheckSetup(WinWaitClose(editor,, 2), "finish capture")
        FocusSample(sample.Hwnd)
        targetEdit.Focus()
        Sleep(450)
        SendEvent("#v")
        CheckSetup(WinWaitActive("Clipboard history ahk_class AutoHotkeyGUI ahk_pid " full,, 3), "installed Win+V")
        Sleep(150)
        SendEvent("^o")
        loop 100 {
            if InStr(targetEdit.Value, "Project notes")
                break
            Sleep(100)
        }
        CheckSetup(InStr(targetEdit.Value, "Project notes"), "ScreenSnappy to Win+V to Ctrl+O")
        sample.Destroy()
        setup.Stop()
        Sleep(550)
        CheckSetup(!WinExist(dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey"), "managed capture exits with main")
    } finally {
        try setup.Stop()
        Sleep(400)
        if !(A_Args.Length && A_Args[1] = "shots")
            A_Clipboard := oldClipboard
        try DirDelete(root, true)
    }
}
try InstallerTest()
catch as e
    ProbeOnError(e, "")
ExitApp(0)
