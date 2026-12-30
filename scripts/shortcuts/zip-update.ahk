#Requires AutoHotkey v2.0
; Startup and on-demand updates for per-user installations. All network access is here.
class ZipUpdate {
    static URL := "https://codeload.github.com/DanielGGordon/ahk-gordon/zip/refs/heads/main"
    static SystemDir := A_WinDir (A_Is64bitOS && A_PtrSize = 4 ? "\Sysnative" : "\System32")

    static TempFolder() {
        folder := A_Temp "\ahk-gordon-update-" ProcessExist() "-" A_TickCount
        if !DllCall("CreateDirectory", "str", folder, "ptr", 0)
            throw OSError()
        return folder
    }

    ; A startup check only compares files. Never run a downloaded installer here.
    ; Cache a GitHub ETag only after the payload matches our factory files. A 304
    ; then needs no download, and a declined update is offered again next launch.
    static Available(dest) {
        folder := this.TempFolder()
        try {
            tag := dest "\current.etag"
            this.Download(folder, tag)
            if !FileExist(folder "\update.zip") || !FileGetSize(folder "\update.zip")
                return false
            if this.Changed(this.Unpack(folder), dest)
                return true
            if FileExist(folder "\latest.etag")
                FileCopy(folder "\latest.etag", tag, true)
            return false
        } finally {
            try DirDelete(folder, true)
        }
    }

    static Check(setup) {
        if setup.Source != setup.Dest || !FileExist(setup.Profile)
            throw Error("Run Check for updates from the installed tray icon.")
        folder := this.TempFolder()
        try {
            ToolTip("Checking GitHub for updates…")
            try {
                this.Download(folder)
                source := this.Unpack(folder)
                changed := this.Changed(source, setup.Dest)
            } finally ToolTip()
            if !changed {
                MsgBox("Your scripts are up to date.", "ahk-gordon", "Iconi")
                return
            }
            if this.Confirm() {
                ; Only run downloaded code after approval. Use the new installer so it
                ; understands any new features, file layout and settings.
                if RunWait('"' A_AhkPath '" "' source '\Install.ahk" --apply-update', source)
                    throw Error("The update did not finish. Check your installation and try again.")
                MsgBox("Your shortcuts have been updated and restarted.", "ahk-gordon", "Iconi")
            }
        } finally {
            try DirDelete(folder, true)
        }
    }

    static Download(folder, tag := "") {
        ; Use the Windows binaries by absolute path. Ignore user curl configuration,
        ; disallow redirects, and bound the wait even if GitHub is unreachable.
        cache := tag = "" ? "" : ' --etag-save latest.etag --etag-compare "' tag '"'
        cmd := '"' this.SystemDir '\curl.exe" -q --fail --silent --proto =https --connect-timeout 10'
            . cache ' --max-time 60 --max-filesize 33554432 --output update.zip "' this.URL '"'
        if RunWait(cmd, folder, "Hide")
            throw Error("Could not download the update from GitHub. Check your connection and try again.")
    }

    static Unpack(folder) {
        if RunWait('"' this.SystemDir '\tar.exe" -xf update.zip', folder, "Hide")
            throw Error("Could not open the downloaded ZIP.")
        source := folder "\ahk-gordon-main"
        for file in ["Install.ahk", "hotkeys.ahk", "keyboard-keys.ahk", "script-keys.ahk",
            "lib\shortcut.ahk", "scripts\shortcuts\zip-update.ahk", "scripts\shortcuts\installed.ahk"]
            if !FileExist(source "\" file)
                throw Error("The download is missing " file ".")
        return source
    }

    ; Compare the distributed files only. The active hotkeys and stored preferences
    ; are personal, so compare shipped hotkeys against the previous factory defaults.
    static Changed(source, dest) {
        for file in ShortcutSetup.Payload(source) {
            installed := dest "\" file
            if !FileExist(installed)
                return true
            current := FileRead(installed, "RAW")
            next := FileRead(source "\" (file = "defaults.ahk" ? "hotkeys.ahk" : file), "RAW")
            if current.Size != next.Size || DllCall("msvcrt\memcmp", "ptr", current, "ptr", next, "uptr", next.Size, "cdecl int")
                return true
        }
        return false
    }

    static Confirm() {
        g := Gui("-MinimizeBox", "ahk-gordon")
        g.BackColor := "F5F8FC"
        g.SetFont("s16 bold c152C45", "Segoe UI")
        g.AddText("x24 y16 w398 h34", "Update available")
        g.SetFont("s10 norm c415772")
        g.AddText("x24 y58 w398 h60", "Install the latest scripts from GitHub? Your selections, custom shortcuts and saved layouts will stay in place.")
        g.AddText("x24 y121 w398 h54", "Your shortcuts will restart. Pin any clipboard items you want to keep before updating.")
        accepted := false
        g.AddButton("x170 y182 w100 h34 Default", "Not now").OnEvent("Click", (*) => g.Hide())
        g.AddButton("x278 y182 w142 h34", "Install update").OnEvent("Click", (*) => (accepted := true, g.Hide()))
        g.OnEvent("Escape", (*) => g.Hide())
        g.Show("w444 h236")
        WinWaitClose(g.Hwnd)
        g.Destroy()
        return accepted
    }
}
