; @label Unzip Latest Download
; @description Unzips the newest .zip in your Downloads folder into the File Explorer folder you are looking at (or the desktop).
; @request unzip the newest zip file in my Downloads folder into the folder I have open in File Explorer
; @test full

Script_UnzipLatestDownload(*) {
    ; Ported from Dan's standalone UnzipLatestDownload (DanielGGordon/autohotkey-scripts): the same finding of the
    ; folder, the newest zip and the unzipping, but the key is the chord, so there is no settings window and no
    ; hotkey of its own. The Downloads folder is Windows' own, the unzipper is 7-Zip when it is installed (its
    ; window shows progress and asks for a password), else Windows' zip support, and a zip with more than one item
    ; at its top goes into a new folder named after it. Nothing already there is ever overwritten.
    target := GetExplorerFolder()
    if !target
        throw Error("Open a normal folder in File Explorer (not This PC, a library, a search or the inside of a zip), or the desktop, and try again.")

    folder := DownloadsFolder()
    zip := NewestZip(folder)
    if zip = ""
        throw Error("There are no .zip files in " folder)

    SplitPath(zip, &zipName)
    result := ExtractZip(zip, target.path)
    if result.cancelled
        return
    if target.view && result.select != ""
        SelectInExplorer(target.view, result.select)
    TrayTip("into " result.dest " (with " result.tool ")", "Unzipped " zipName, "Iconi Mute")

    ; The folder shown in the active File Explorer window (the active tab on Windows 11), or the desktop.
    ; Answers {path, view}, or "" when the window shows no real folder.
    GetExplorerFolder() {
        static IID_IShellBrowser := "{000214E2-0000-0000-C000-000000000046}"
        hwnd := WinActive("A")
        if !hwnd
            return ""
        cls := WinGetClass(hwnd)
        if cls = "Progman" || cls = "WorkerW"
            return {path: A_Desktop, view: ""}
        if cls != "CabinetWClass" && cls != "ExploreWClass"
            return ""
        activeTab := 0
        try activeTab := ControlGetHwnd("ShellTabWindowClass1", hwnd)
        for window in ComObject("Shell.Application").Windows {
            try {
                if window.HWND != hwnd
                    continue
                if activeTab {
                    ; Windows 11 tabs: every tab is its own entry with the same HWND; keep the active one.
                    browser := ComObjQuery(window, IID_IShellBrowser, IID_IShellBrowser)
                    ComCall(3, browser, "Ptr*", &tab := 0)     ; IOleWindow::GetWindow
                    if tab != activeTab
                        continue
                }
                path := window.Document.Folder.Self.Path
                return DirExist(path) ? {path: path, view: window} : ""
            }
        }
        return ""
    }

    ; Where Windows keeps the Downloads folder (it can be moved in its Properties, Location tab).
    DownloadsFolder() {
        static FOLDERID_Downloads := "{374DE290-123F-4565-9164-39C4925E467B}"
        guid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", FOLDERID_Downloads, "Ptr", guid)
        if DllCall("shell32\SHGetKnownFolderPath", "Ptr", guid, "UInt", 0, "Ptr", 0, "Ptr*", &pPath := 0) = 0 {
            path := StrGet(pPath, "UTF-16")
            DllCall("ole32\CoTaskMemFree", "Ptr", pPath)
            if DirExist(path)
                return path
        }
        fallback := EnvGet("USERPROFILE") "\Downloads"
        if !DirExist(fallback)
            throw Error("The Downloads folder " fallback " does not exist.")
        return fallback
    }

    ; The newest .zip: the latest creation or modification time (a download is created when it arrives, but a
    ; copied-in zip keeps its old creation date). Skips empty zips and ones still downloading.
    NewestZip(dir) {
        newest := "", newestTime := 0
        loop files dir "\*.zip", "F" {
            if A_LoopFileExt != "zip"                          ; "*.zip" also matches .zipx through 8.3 names
                continue
            if A_LoopFileSize = 0 || FileExist(A_LoopFileFullPath ".part")
                continue
            t := Max(A_LoopFileTimeCreated, A_LoopFileTimeModified)
            if t > newestTime
                newest := A_LoopFileFullPath, newestTime := t
        }
        return newest
    }

    ; Unzips into a new "Unzipping <name>" folder first and then moves the contents into place, so nothing that is
    ; already there is overwritten: a taken name gets " (2)", " (3)" ... added. On any failure that temporary
    ; folder is removed again. Answers {cancelled, dest, select, tool}.
    ExtractZip(zipPath, destFolder) {
        SplitPath(zipPath, , , , &baseName)
        temp := UniquePath(destFolder, "Unzipping " baseName, true)
        DirCreate(temp)
        sevenZip := Find7Zip()
        try {
            if sevenZip {
                if UnzipWith7Zip(sevenZip, zipPath, temp) = "cancelled" {
                    CleanUp(temp)
                    return {cancelled: true, dest: "", select: "", tool: "7-Zip"}
                }
            } else
                UnzipWithWindows(zipPath, temp)
            found := []
            loop files temp "\*", "FD"
                found.Push({path: A_LoopFileFullPath, name: A_LoopFileName, isDir: InStr(A_LoopFileAttrib, "D")})
            if found.Length = 0
                throw Error("The zip file is empty.")
        } catch as err {
            CleanUp(temp)
            throw err
        }
        tool := sevenZip ? "7-Zip" : "Windows"

        if found.Length > 1 {
            ; Into a new folder named after the zip, so loose files do not spill everywhere.
            dest := UniquePath(destFolder, baseName, true)
            DirMove(temp, dest)
            ShellNotify(0x20000, temp, dest)                   ; SHCNE_RENAMEFOLDER
            return {cancelled: false, dest: dest, select: LeafName(dest), tool: tool}
        }

        ; One item at the top (the usual case): straight into the current folder.
        f := found[1]
        moved := UniquePath(destFolder, f.name, f.isDir)
        if f.isDir
            DirMove(f.path, moved)
        else
            FileMove(f.path, moved)
        try DirDelete(temp)                                    ; only if empty
        ShellNotify(0x10, temp)                                ; SHCNE_RMDIR
        return {cancelled: false, dest: destFolder, select: LeafName(moved), tool: tool}
    }

    CleanUp(dir) {
        try DirDelete(dir, true)
        ShellNotify(0x10, dir)                                 ; SHCNE_RMDIR
    }

    ; Tells open Explorer windows about a change right away; otherwise one keeps showing a folder that was created
    ; and removed within a second until F5 is pressed.
    ShellNotify(event, path, path2 := "") {
        DllCall("shell32\SHChangeNotify", "Int", event, "UInt", 0x1005, "WStr", path     ; SHCNF_PATHW | SHCNF_FLUSH
            , path2 = "" ? "Ptr" : "WStr", path2 = "" ? 0 : path2)
    }

    ; 7-Zip's own window shows the progress, asks for the password of an encrypted zip and reports any error.
    ; Files downloaded from the internet stay marked as such (-snz, 7-Zip 22 and later). Answers "cancelled" when
    ; the window was cancelled, else "" (and throws when 7-Zip failed).
    UnzipWith7Zip(sevenZip, zipPath, toFolder) {
        exe := sevenZip.gui != "" ? sevenZip.gui : sevenZip.cli
        cmd := '"' exe '" x "' zipPath '" -o"' toFolder '" -y'
        if sevenZip.version >= 22
            cmd .= " -snz"
        code := RunWait(cmd, , sevenZip.gui != "" ? "" : "Hide")
        if code = 255
            return "cancelled"
        if code > 1                                            ; 1 = warnings only, the files are there
            throw Error("7-Zip could not unzip it (error " code "). The zip may be damaged, or the password was wrong.")
        return ""
    }

    ; Windows' own zip support: Explorer's progress window, and files downloaded from the internet stay marked as
    ; such (Windows still warns before running them).
    UnzipWithWindows(zipPath, toFolder) {
        shell := ComObject("Shell.Application")
        zipNs := shell.NameSpace(zipPath)
        if !IsObject(zipNs)
            throw Error("Windows could not open it as a zip file. It may be damaged or not a real zip.")
        items := zipNs.Items()
        if items.Count = 0
            throw Error("The zip file is empty.")
        toNs := shell.NameSpace(toFolder)
        if !IsObject(toNs)
            throw Error("Windows could not open the folder " toFolder)
        toNs.CopyHere(items, 0)                                ; returns when the unzipping is done
    }

    ; 7-Zip's install folder, from its registry entry or the usual places. Answers "" when it is not installed,
    ; else {dir, gui: 7zG.exe (has a window) or "", cli: 7z.exe or "", version: major}.
    Find7Zip() {
        dirs := []
        for key in ["HKLM\SOFTWARE\7-Zip", "HKCU\SOFTWARE\7-Zip", "HKLM\SOFTWARE\WOW6432Node\7-Zip"]
            for value in ["Path64", "Path"]
                try dirs.Push(RegRead(key, value))
        for env in ["ProgramW6432", "ProgramFiles", "ProgramFiles(x86)"]
            if EnvGet(env) != ""
                dirs.Push(EnvGet(env) "\7-Zip")
        for dir in dirs {
            dir := RTrim(dir, "\")
            gui := FileExist(dir "\7zG.exe") ? dir "\7zG.exe" : ""
            cli := FileExist(dir "\7z.exe") ? dir "\7z.exe" : ""
            if gui = "" && cli = ""
                continue
            version := 0
            try version := Integer(StrSplit(FileGetVersion(gui != "" ? gui : cli), ".")[1])
            return {dir: dir, gui: gui, cli: cli, version: version}
        }
        return ""
    }

    ; folder\name, or "name (2)", "name (3)" ... if that is taken. For a file the number goes before the extension.
    UniquePath(dir, name, isDir) {
        dir := RTrim(dir, "\")
        stem := name, ext := ""
        if !isDir {
            SplitPath(name, , , &ext, &stem)
            if ext != ""
                ext := "." ext
        }
        path := dir "\" name, n := 1
        while FileExist(path) {
            n += 1
            path := dir "\" stem " (" n ")" ext
        }
        return path
    }

    LeafName(path) {
        SplitPath(RTrim(path, "\"), &leaf)
        return leaf
    }

    ; Selects (and scrolls to) the unzipped item in the Explorer window.
    SelectInExplorer(view, name) {
        loop 20 {
            try {
                item := view.Document.Folder.ParseName(name)
                if IsObject(item) {
                    view.Document.SelectItem(item, 1 | 4 | 8 | 16)   ; select, deselect others, show, focus
                    return
                }
            }
            Sleep(100)
        }
    }
}
