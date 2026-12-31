#Requires AutoHotkey v2.0
#SingleInstance Ignore
#Include %A_LineFile%\..\lib\shortcut.ahk
#Include %A_LineFile%\..\scripts\shortcuts\zip-update.ahk
; Run from an extracted ZIP or from the installed tray menu. Never edit the Git checkout.
if A_LineFile = A_ScriptFullPath {
    SetWorkingDir(A_Temp)
    mode := A_Args.Length ? A_Args[1] : ""
    try {
        setup := ShortcutSetup()
        if mode = "--check" {
            ZipUpdate.Check(setup)
            ExitApp(0)
        }
        if mode = "--apply-update" {
            setup.Update()
            ExitApp(0)
        }
        setup.Show()
    } catch as e {
        hint := mode = "--check" ? "You can also extract a fresh ZIP and run Install.ahk."
            : mode = "--apply-update" ? "The update could not be installed." : "Extract the whole download before running Install.ahk."
        MsgBox(e.Message "`n`n" hint, "ahk-gordon", "Iconx")
        ExitApp(1)
    }
}

class ShortcutSetup {
    __New(source := A_ScriptDir, dest := EnvGet("LOCALAPPDATA") "\ahk-gordon\shortcuts",
        menu := A_Programs "\ahk-gordon", startup := A_Startup "\ahk-gordon shortcuts.lnk") {
        this.Source := source, this.Dest := dest, this.Menu := menu, this.Startup := startup
        this.Profile := dest "\selection.ini"
        this.Features := [
            ["clipboard", "Clipboard history and image text", "Win+V", "lib\clipboard-history.ahk"],
            ["capture", "ScreenSnappy screenshots", "PrtSc or Win+Shift+S", ""],
            ["snap", "Snap one window", "Ctrl+Win+Alt+Arrow", "lib\snap.ahk"],
            ["split", "Arrange several windows", "Ctrl+Win+Alt+1 to 6", "lib\snap-split.ahk"],
            ["picker", "Visual layout picker", "Ctrl+Win+Alt+Space", "scripts\windows\snap-picker.ahk"],
            ["save", "Save windows and browser URLs", "Ctrl+Win+Alt+F5 / F1", "scripts\windows\snap-save.ahk"],
            ["editor", "Shortcut editor", "Ctrl+Win+Alt+S", "scripts\shortcuts\shortcut-editor.ahk"],
            ["keyboard", "Extra window keys for QMK", "F13 to F24 layers", "scripts\shortcuts\snap-keyboard.ahk"]
        ]
        ; The update action depends on a Git checkout. Discover the other keyboard scripts by contract.
        this.Tools := Map()
        for line in StrSplit(FileRead(source "\script-keys.ahk", "UTF-8"), "`n", "`r") {
            if !RegExMatch(line, '^\s*\["([+#!^]+[a-zA-Z0-9]+)",\s*Script_(\w+)\]', &m) || m[2] = "Update"
                continue
            file := "scripts\" m[2] ".ahk", id := "tool_" m[2]
            label := RegExMatch(FileRead(source "\" file, "UTF-8"), "m)^; @label (.+)", &l) ? Trim(l[1], " `r") : m[2]
            this.Tools[id] := {name: m[2], key: m[1]}
            this.Features.Push([id, label, Shortcut.Text(m[1]), file])
        }
    }

    ; Restore the user's exact selection. A missing enabled feature needs a manual choice.
    Update() {
        if !FileExist(this.Profile) || this.Source = this.Dest
            throw Error("No installed selection to update.")
        chosen := Map()
        for line in StrSplit(IniRead(this.Profile, "Features"), "`n", "`r") {
            pair := StrSplit(line, "=")
            if pair.Length = 2 && pair[2] = "1"
                chosen[pair[1]] := true
        }
        available := Map()
        for row in this.Features
            available[row[1]] := true
        for id in chosen
            if !available.Has(id)
                throw Error("A selected feature is no longer available. Run the new installer to review your choices.")
        if !chosen.Count
            throw Error("No shortcuts are selected.")
        this.Install(chosen, false, true)
    }

    Show() {
        installed := FileExist(this.Profile)
        g := Gui("-MinimizeBox", "ahk-gordon")
        g.BackColor := "F5F8FC"
        g.SetFont("s16 bold c152C45", "Segoe UI")
        g.AddText("x24 y16 w485 h34", "Choose your shortcuts")
        g.SetFont("s10 norm c415772")
        g.AddText("x24 y56 w490 h24", "Only checked features will run. Change them anytime from the tray.")
        g.SetFont("s10 c152C45")
        this.Boxes := Map()
        y := 92
        for row in this.Features {
            box := g.AddCheckBox("x26 y" y " w294 h25", StrReplace(row[2], "&", "&&"))
            box.Value := IniRead(this.Profile, "Features", row[1], "0") = "1"
            this.Boxes[row[1]] := box
            g.AddText("x326 y" y " w188 h25 +0x200 c486686", row[3])
            y += 30
        }
        g.AddText("x24 y" (y+6) " w482 h1 BackgroundD6DFEB")
        this.SignIn := g.AddCheckBox("x26 y" (y+18) " w460 h25", "Start my shortcuts when I sign in")
        this.SignIn.Value := this.StartsAtLogin()
        this.AutoCheck := g.AddCheckBox("x26 y" (y+48) " w460 h25", "Check GitHub for updates at startup")
        this.AutoCheck.Value := IniRead(this.Profile, "Updates", "CheckAtStartup", "1") = "1"
        y += 30
        g.SetFont("s9 c415772")
        g.AddText("x26 y" (y+51) " w480 h42", "Applying changes restarts your shortcuts. Clipboard history is kept. ScreenSnappy keeps up to 100 local PNGs.")
        g.SetFont("s10")
        g.AddButton("x268 y" (y+100) " w92 h34", "Cancel").OnEvent("Click", (*) => g.Destroy())
        g.AddButton("x368 y" (y+100) " w138 h34 Default", installed ? "Apply changes" : "Install and run").OnEvent("Click", (*) => this.Apply(g))
        g.OnEvent("Escape", (*) => g.Destroy())
        g.Show("w532 h" (y+152))
        return g
    }

    StartsAtLogin() {
        if !FileExist(this.Startup)
            return false
        FileGetShortcut(this.Startup,,, &args)
        return args = '"' this.Dest '\main.ahk"'
    }

    Apply(g) {
        chosen := Map()
        for id, box in this.Boxes
            if box.Value
                chosen[id] := true
        if !chosen.Count {
            MsgBox("Choose at least one feature.", "ahk-gordon", "Owner" g.Hwnd)
            return
        }
        g.Opt("+Disabled")
        try {
            this.Install(chosen, this.SignIn.Value, false, this.AutoCheck.Value)
            g.Destroy()
            TrayTip("Your shortcuts are running. Find Choose scripts in the Start menu.", "ahk-gordon")
        } catch as e {
            g.Opt("-Disabled")
            MsgBox(e.Message "`n" e.Extra, "Could not apply changes", "Iconx Owner" g.Hwnd)
        }
    }

    ; The editor rewrites quoted keys in the active sections. Keep those edits even across
    ; disabling and re-enabling a feature. Preserve new defaults for untouched sections.
    Sections(path) {
        parts := Map("header", ""), id := "header"
        groups := Map("window snapping", "snap", "layouts: several windows at once", "split",
            "layout picker", "picker", "saved arrangements", "save", "clipboard history", "clipboard", "shortcut editor", "editor")
        loop parse FileRead(path, "UTF-8"), "`n", "`r" {
            line := A_LoopField
            if RegExMatch(line, "^; ---- (.*?) -{3,}", &m)
                id := groups[m[1]], parts[id] := ""
            if RegExMatch(line, "^SnapModifier\s*:=")
                parts["modifier"] := line "`n"
            else
                parts[id] .= line "`n"
        }
        for key, block in parts
            parts[key] := RTrim(block, "`n") "`n`n"
        return parts
    }

    WriteSettings(stage, chosen) {
        source := this.Source (this.Source = this.Dest ? "\defaults.ahk" : "\hotkeys.ahk")
        defaults := this.Sections(source)
        settings := defaults.Clone()
        if FileExist(this.Profile) {
            old := this.Sections(this.Dest "\defaults.ahk")
            prior := this.Sections(this.Dest "\settings.ahk")
            for id, block in this.Sections(this.Dest "\hotkeys.ahk")
                prior[id] := block
            for id, block in prior
                if old.Has(id) && block != old[id]
                    settings[id] := block
        }
        all := "", active := ""
        for id in ["header", "modifier", "snap", "split", "picker", "save", "clipboard", "editor"] {
            all .= settings[id]
            if id = "header" || id = "modifier" || chosen.Has(id)
                active .= settings[id]
        }
        FileOpen(stage "\settings.ahk", "w", "UTF-8").Write(all)
        FileOpen(stage "\hotkeys.ahk", "w", "UTF-8").Write(active)
    }

    Entry(chosen) {
        s := '#Requires AutoHotkey v2.0`n#SingleInstance Force`n; Generated by Install.ahk`nPersistent()`n'
        s .= "#Include scripts\shortcuts\installed.ahk`n"
        s .= '#Include lib\shortcut.ahk`n'
        rows := "", actions := ""
        for row in this.Features {
            id := row[1]
            if !chosen.Has(id)
                continue
            if row[4] != ""
                s .= "#Include " row[4] "`n"
            if this.Tools.Has(id) {
                t := this.Tools[id]
                rows .= '    ["' t.key '", Script_' t.name '],`n'
                actions .= 'A_TrayMenu.Insert("1&", "' RegExReplace(t.name, "([a-z])([A-Z])", "$1 $2") '", _ScriptHotkey(Script_' t.name '))`n'
            }
        }
        if chosen.Has("picker") && !chosen.Has("snap")
            s .= "SnapKeys := []`n"
        s .= "#Include hotkeys.ahk`n"
        if chosen.Has("keyboard")
            s .= "#Include keyboard-keys.ahk`n"
        if rows
            s .= "#Include scripts\shortcuts\script-keyboard.ahk`nScriptKeysBind([`n" rows "])`n" actions
        if chosen.Has("capture")
            s .= "#Include scripts\capture\start.ahk`n"
        return s "InstalledReady()`n"
    }

    ; Keep the updater and installer in agreement about which files are distributed.
    static Payload(source) {
        files := ["Install.ahk", "defaults.ahk", "keyboard-keys.ahk", "script-keys.ahk", "scripts\capture\LICENSE"]
        for folder in ["lib", "scripts"] {
            loop files source "\" folder "\*.ahk", "FR"
                files.Push(SubStr(A_LoopFileFullPath, StrLen(source) + 2))
        }
        return files
    }

    Stage(stage, chosen) {
        DirCreate(stage "\scripts\capture")
        if FileExist(this.Profile)
            DirCopy(this.Dest, stage, true)
        for file in ShortcutSetup.Payload(this.Source) {
            from := file = "defaults.ahk" && this.Source != this.Dest ? "hotkeys.ahk" : file
            SplitPath(stage "\" file,, &parent)
            DirCreate(parent)
            FileCopy(this.Source "\" from, stage "\" file, true)
        }
        this.WriteSettings(stage, chosen)
        FileOpen(stage "\main.ahk", "w", "UTF-8").Write(this.Entry(chosen))
        for row in this.Features
            IniWrite(chosen.Has(row[1]), stage "\selection.ini", "Features", row[1])
        this.Validate(stage "\main.ahk")
        if chosen.Has("capture")
            this.Validate(stage "\scripts\capture\ScreenSnappy.ahk")
    }

    Validate(path) {
        SplitPath(path,, &folder)
        ; A load-time warning can open a hidden dialog even with /ErrorStdOut.
        ; Fail validation instead of leaving the installer stuck behind that dialog.
        local pid := 0, started := A_TickCount, aborted := false
        SetTimer(CheckValidator, 150)
        try {
            if RunWait('"' A_AhkPath '" /ErrorStdOut /Validate "' path '"', folder, "Hide", &pid) || aborted
                throw Error("AutoHotkey could not validate this selection. Check the downloaded files and shortcut settings.")
        } finally SetTimer(CheckValidator, 0)

        CheckValidator() {
            DetectHiddenWindows(true)
            if pid && (WinExist("ahk_class #32770 ahk_pid " pid) || A_TickCount - started > 30000) {
                aborted := true
                try ProcessClose(pid)
            }
        }
    }

    Stop() {
        DetectHiddenWindows(true)
        SetTitleMatchMode(1)
        hwnd := WinExist(this.Dest "\main.ahk - AutoHotkey ahk_class AutoHotkey")
        if !hwnd
            return false
        capture := WinExist(this.Dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey")
        ; Every caller starts the shortcuts again: clipboard history keeps its clips for that start.
        DllCall("SetProp", "ptr", hwnd, "str", "ahk-gordon.restart", "ptr", 1)
        PostMessage(0x111, 65307, 0,, hwnd) ; ID_FILE_EXIT
        if !WinWaitClose(hwnd,, 4) {
            DllCall("RemoveProp", "ptr", hwnd, "str", "ahk-gordon.restart", "ptr")
            throw Error("Exit ahk-gordon from the tray and try again.")
        }
        if capture
            WinWaitClose(capture,, 2)
        return true
    }

    ; Window properties disappear with the process, so a previous start cannot
    ; signal success. ScreenSnappy must finish its own startup too.
    Start(verify := false, capture := false) {
        args := verify ? " --verify-start" : ""
        Run('"' A_AhkPath '" "' this.Dest '\main.ahk"' args, this.Dest,, &pid)
        if !verify
            return pid
        DetectHiddenWindows(true)
        loop 200 {
            if !ProcessExist(pid)
                break
            if Ready("ahk_class AutoHotkey ahk_pid " pid)
                && (!capture || Ready(this.Dest "\scripts\capture\ScreenSnappy.ahk - AutoHotkey ahk_class AutoHotkey"))
                return pid
            Sleep(50)
        }
        this.Stop()
        throw Error("The new shortcuts did not finish starting.")

        Ready(title) {
            hwnd := WinExist(title)
            return hwnd && DllCall("GetProp", "ptr", hwnd, "str", "ahk-gordon.ready", "ptr")
        }
    }

    Install(chosen, signIn, updating := false, autoCheck?) {
        dest := this.Dest, stage := dest ".new-" ProcessExist(), backup := dest ".old-" ProcessExist()
        if signIn && FileExist(this.Startup) && !this.StartsAtLogin()
            throw Error("A different sign-in shortcut already uses this name.",, this.Startup)
        if (DirExist(dest) && !FileExist(this.Profile)) || DirExist(stage) || DirExist(backup)
            throw Error("Installation folder already exists without a matching profile.",, dest)
        try {
            this.Stage(stage, chosen)
            if IsSet(autoCheck)
                IniWrite(autoCheck, stage "\selection.ini", "Updates", "CheckAtStartup")
            if this.Source != dest && FileExist(stage "\current.etag")
                FileDelete(stage "\current.etag")
            running := this.Stop()
            try {
                if DirExist(dest)
                    DirMove(dest, backup)
                DirMove(stage, dest)
                if !updating {
                    DirCreate(this.Menu)
                    for name, file in Map("Run shortcuts", "main.ahk", "Choose scripts", "Install.ahk")
                        FileCreateShortcut(A_AhkPath, this.Menu "\" name ".lnk", dest, '"' dest "\" file '"')
                    if signIn
                        FileCreateShortcut(A_AhkPath, this.Startup, dest, '"' dest '\main.ahk"')
                    else if this.StartsAtLogin()
                        FileDelete(this.Startup)
                }
                pid := this.Start(updating, chosen.Has("capture"))
            } catch as e {
                if !DirExist(stage) && DirExist(dest)
                    DirMove(dest, stage)
                if DirExist(backup)
                    DirMove(backup, dest)
                if running
                    this.Start()
                throw e
            }
            if DirExist(backup)
                try DirDelete(backup, true)
            if !chosen.Has("clipboard") ; nothing will read it
                try FileDelete(dest "\..\clipboard-restart.dat")
            return pid
        } finally {
            if DirExist(stage)
                try DirDelete(stage, true)
        }
    }
}
