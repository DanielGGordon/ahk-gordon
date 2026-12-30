#Requires AutoHotkey v2.0
#Include lib\winprobe.ahk
#Include ..\Install.ahk

CheckZip(ok, what) {
    if !ok
        throw Error(what)
    FileAppend("PASS " what "`n", "*")
}

; Use the real ZIP reader and downloaded installer against an isolated per-user install.
class TestUpdate extends ZipUpdate {
    static Download(folder, tag := "") {
        if tag {
            if FileExist(tag) && FileRead(tag) = this.Version
                return ; GitHub reports that the ZIP hasn't changed
            FileAppend(this.Version, folder "\latest.etag")
        }
        FileCopy(this.Archive, folder "\update.zip")
    }
}

ClickUpdate(accept, screenshot := "") {
    dlg := WinWait("ahk-gordon ahk_class AutoHotkeyGUI ahk_pid " ProcessExist(),, 3)
    if !dlg
        throw Error("No update dialog")
    if screenshot {
        WinMove(80, 100,,, dlg)
        WinActivate(dlg)
        Sleep(400)
        r := FrameOf(dlg)
        CheckZip(SaveScreenPng(screenshot, r.l-24, r.t-24, r.w+48, r.h+48), "capture update confirmation")
    }
    ControlClick(accept ? "Install update" : "Not now", dlg)
}

CloseResult() {
    h := WinExist("ahk-gordon ahk_class #32770 ahk_pid " ProcessExist())
    if h {
        FileAppend(WinGetText(h) "`n", "*")
        WinClose(h)
    }
}

TestZip() {
    SplitPath(A_ScriptDir,, &repo)
    root := repo "\out\Update test " ProcessExist()
    DirCreate(root)
    EnvSet("LOCALAPPDATA", root)
    dest := root "\ahk-gordon\shortcuts"
    menu := root "\Start menu", login := root "\Sign in.lnk"
    setup := ShortcutSetup(repo, dest, menu, login)
    back := Gui("-Caption +ToolWindow")
    back.BackColor := "DCE8F5"
    back.Show("Maximize")
    try {
        SetTimer(ClickUpdate.Bind(false, repo "\out\update.png"), -250)
        CheckZip(!ZipUpdate.Confirm(), "Not now cancels")
        back.Destroy()
        if A_Args.Length && A_Args[1] = "shots"
            return
        pid := setup.Install(Map("picker", true, "editor", true, "capture", true), true, false, false)
        installed := ShortcutSetup(dest, dest, menu, login)
        CheckZip(!ZipUpdate.Changed(repo, dest), "identical install")
        keys := dest "\hotkeys.ahk"
        modified := StrReplace(FileRead(keys), 'SnapPickerKey := "Space"', 'SnapPickerKey := "F9"')
        FileOpen(keys, "w", "UTF-8").Write(modified)
        FileAppend("keep me", dest "\saved-arrangements.ini")
        CheckZip(!ZipUpdate.Changed(repo, dest), "user edits do not trigger updates")
        source := root "\ahk-gordon-main"
        DirCreate(source)
        for name in ShortcutSetup.Payload(repo) {
            if name = "defaults.ahk"
                name := "hotkeys.ahk"
            SplitPath(source "\" name,, &parent)
            DirCreate(parent)
            FileCopy(repo "\" name, source "\" name)
        }
        FileAppend("`n; New version`n", source "\lib\shortcut.ahk")
        CheckZip(ZipUpdate.Changed(source, dest), "new version found")
        TestUpdate.Archive := root "\sample.zip"
        tar := '"' ZipUpdate.SystemDir '\tar.exe" -acf sample.zip ahk-gordon-main'
        CheckZip(!RunWait(tar, root, "Hide"), "create fixture")
        TestUpdate.Version := "version-1"
        CheckZip(TestUpdate.Available(dest) && !FileExist(dest "\current.etag"), "startup finds changes and leaves them pending")
        CheckZip(ProcessExist(pid) && TestUpdate.Available(dest), "startup check only notifies, never applies")
        DetectHiddenWindows(false)
        SetTimer(ClickUpdate.Bind(false), -300)
        TestUpdate.Check(installed)
        CheckZip(ProcessExist(pid) && ZipUpdate.Changed(source, dest), "decline leaves old process and files alone")

        SetTimer(ClickUpdate.Bind(true), -300)
        SetTimer(CloseResult, 150)
        try TestUpdate.Check(installed)
        finally SetTimer(CloseResult, 0)
        CheckZip(!ProcessExist(pid) && !ZipUpdate.Changed(source, dest), "accepted update runs the new installer")
        CheckZip(FileRead(keys) = modified && FileRead(dest "\saved-arrangements.ini") = "keep me" && FileExist(login), "keys, layouts and sign-in preserved")
        CheckZip(!InStr(FileRead(dest "\main.ahk"), "clipboard-history") && IniRead(installed.Profile, "Features", "picker") = 1, "selection preserved")
        CheckZip(IniRead(installed.Profile, "Updates", "CheckAtStartup") = "0", "update preserves startup check opt-out")
        CheckZip(!TestUpdate.Available(dest) && FileRead(dest "\current.etag") = "version-1", "matching version cached")
        archive := TestUpdate.Archive
        TestUpdate.Archive := "no download expected"
        CheckZip(!TestUpdate.Available(dest), "unchanged version skips ZIP")
        TestUpdate.Archive := archive
        DetectHiddenWindows(true)
        title := dest "\main.ahk - AutoHotkey ahk_class AutoHotkey"
        main := WinGetPID(title)
        bad := ShortcutSetup(source, dest, menu, login)
        broken := source "\scripts\shortcuts\installed.ahk"
        child := source "\scripts\capture\ScreenSnappy.ahk"
        childCode := FileRead(child, "UTF-8")
        FileAppend("`nthis is invalid syntax ((`n", child, "UTF-8")
        failed := false
        try bad.Update()
        catch
            failed := true
        CheckZip(failed && ProcessExist(main), "ScreenSnappy validation failure leaves old install running")
        FileOpen(child, "w", "UTF-8").Write(childCode)
        original := FileRead(broken, "UTF-8")
        FileAppend("`nthis is invalid syntax ((`n", broken, "UTF-8")
        failed := false
        try bad.Update()
        catch
            failed := true
        CheckZip(failed && ProcessExist(main), "validation failure leaves installed copy running")
        FileOpen(broken, "w", "UTF-8").Write(original '`nthrow Error("unreachable code warning")`n')
        failed := false
        try bad.Update()
        catch
            failed := true
        CheckZip(failed && ProcessExist(main), "hidden validator dialog fails safely")
        FileOpen(broken, "w", "UTF-8").Write(original '`nif A_ScriptName = "main.ahk"`n    throw Error("simulated start failure")`n')
        failed := false
        try bad.Update()
        catch
            failed := true
        CheckZip(failed && WinWait(title,, 3) && !ProcessExist(main) && FileRead(dest "\scripts\shortcuts\installed.ahk", "UTF-8") = original,
            "startup failure restores and relaunches previous files")
        ; A capture child can parse but fail before it has initialized.
        FileOpen(broken, "w", "UTF-8").Write(original)
        childTest := StrReplace(childCode, "GdipStartup()", 'if verifyStart`n    ExitApp(1)',,, 1)
        FileOpen(child, "w", "UTF-8").Write(childTest)
        main := WinGetPID(title)
        failed := false
        try bad.Update()
        catch
            failed := true
        CheckZip(failed && WinWait(title,, 3) && !ProcessExist(main)
            && WinWait(dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey",, 3),
            "capture startup failure rolls back and restores both processes")
        FileOpen(TestUpdate.Archive, "w").Write("bad zip")
        failed := false
        try TestUpdate.Check(installed)
        catch
            failed := true
        CheckZip(failed && WinExist(title), "broken ZIP leaves installed copy running")
    } finally {
        try setup.Stop()
        Sleep(350)
        try DirDelete(root, true)
    }
}
try TestZip()
catch as e
    ProbeOnError(e, "")
ExitApp(0)
