#Requires AutoHotkey v2.0
; One active web page per browser window. Never sends keys, touches the clipboard or navigates a tab.
class BrowserPages {
    static Supported(w) => (w.exe = "chrome.exe" && w.class = "Chrome_WidgetWin_1")
        || (w.exe = "firefox.exe" && w.class = "MozillaWindowClass")

    ; Exclude browser commands, files, embedded credentials and anything that can break argument quoting.
    static Valid(url) => StrLen(url) <= 8192 && RegExMatch(url, 'i)^https?://[^/?#@\s"\\\x00-\x1f]+(?:[/?#][^\s"\\\x00-\x1f]*)?\z')

    static Page(w) => w.HasOwnProp("url") && w.url != "" && this.Supported(w) && this.Valid(w.url) ? w.url : ""

    static Read(w, allowBar := true) {
        if !this.Supported(w) || !SnapSave._Answers(w.hwnd)
            return ""
        try {
            url := w.exe = "firefox.exe" ? this.Firefox(w.hwnd) : this.Chrome(w.hwnd, allowBar)
            if this.Valid(url)
                return url
        }
        return ""
    }

    ; Prefer the document, which includes the scheme and any www. prefix. Fully covered
    ; Chrome windows sometimes expose only the omnibox. Never read an in-progress edit.
    static Chrome(hwnd, allowBar) {
        static document := 0, bar := 0
        uia := Taskbar._GetUia()
        if !document {
            v := Buffer(24, 0)
            NumPut("ushort", 3, v), NumPut("int", 50030, v, 8) ; VT_I4, UIA_DocumentControlTypeId
            ComCall(23, uia, "int", 30003, "ptr", v, "ptr*", &c := 0)
            document := ComValue(13, c)
        }
        ComCall(6, uia, "ptr", hwnd, "ptr*", &p := 0)
        if !p
            return ""
        root := ComValue(13, p)
        if (url := this._Value(root, document)) != "" || !allowBar
            return url
        if !bar {
            v := Buffer(24, 0)
            b := DllCall("oleaut32\SysAllocString", "str", "OmniboxViewViews", "ptr")
            NumPut("ushort", 8, v), NumPut("ptr", b, v, 8)
            try ComCall(23, uia, "int", 30012, "ptr", v, "ptr*", &c := 0) ; UIA_ClassNamePropertyId
            finally DllCall("oleaut32\SysFreeString", "ptr", b)
            bar := ComValue(13, c)
        }
        url := this._Value(root, bar, true)
        if RegExMatch(url, "i)^[a-z0-9-]+(?:\.[a-z0-9-]+)+(?::[0-9]+)?(?:[/?#]|$)")
            url := "https://" url
        return RegExMatch(url, "i)^https?://[^/?#]+$") ? url "/" : url
    }

    static _Value(root, condition, skipFocused := false) {
        ComCall(5, root, "int", 4, "ptr", condition, "ptr*", &p := 0) ; FindFirst
        if !p
            return ""
        element := ComValue(13, p), v := Buffer(24, 0)
        if skipFocused {
            ComCall(26, element, "int*", &focused := 0) ; CurrentHasKeyboardFocus
            if focused
                return ""
        }
        ComCall(10, element, "int", 30045, "ptr", v) ; UIA_ValueValuePropertyId
        try return NumGet(v, "ushort") = 8 && (s := NumGet(v, 8, "ptr")) ? StrGet(s, "UTF-16") : ""
        finally DllCall("oleaut32\VariantClear", "ptr", v)
    }

    static Firefox(hwnd) {
        NumPut("int64", 0x20400, "int64", 0x46000000000000C0, iid := Buffer(16))
        if DllCall("oleacc\AccessibleObjectFromWindow", "ptr", hwnd, "uint", 0xFFFFFFFC, "ptr", iid, "ptr*", &p := 0)
            return ""
        root := ComValue(9, p, 1)
        return root.accNavigate(0x1009, 0).accValue(0)
    }

    static Any(entries) {
        for e in entries
            if this.Page(e)
                return true
        return false
    }

    ; Accessibility may be initialized lazily. Retry all pending windows against one deadline.
    static Capture(entries, waitMs := 700) {
        start := A_TickCount, deadline := start + waitMs, count := 0, pending := []
        for w in entries
            if this.Supported(w) && SnapSave._Answers(w.hwnd)
                pending.Push(w)
        while pending.Length {
            again := []
            for w in pending {
                w.url := this.Read(w, !waitMs || A_TickCount - start >= Min(350, waitMs))
                if w.url != ""
                    count++
                else
                    again.Push(w)
            }
            if !again.Length || A_TickCount >= deadline
                break
            pending := again
            Sleep(70)
        }
        return count
    }

    ; First give each cold browser a chance to restore its session. Then request all remaining
    ; windows together so one redirected or slow page cannot prevent another from opening.
    static Prepare(entries) {
        pages := [], browsers := Map(), attempts := Map()
        for e in entries {
            if this.Page(e) {
                pages.Push(e)
                browsers[StrLower(e.exe)] := true
            }
        }
        deadline := A_TickCount + 15000
        loop {
            live := [], urls := Map()
            for exe in browsers {
                for h in WinGetList("ahk_exe " exe)
                    if SnapSave._Ordinary(h)
                        live.Push(SnapSave._Live(h))
            }
            this.Capture(live, A_Index = 1 ? 700 : 0)
            for w in live
                if url := this.Page(w)
                    urls[w.hwnd] := url
            matched := SnapSave.Match(pages, live)
            pending := this.Pending(pages, matched, attempts, A_TickCount)
            for i in pending {
                attempts[i] := 0
                try {
                    if this.Launch(pages[i])
                        attempts[i] := A_TickCount
                }
            }
            waiting := false
            for i, tick in attempts
                if tick && !matched[i].live
                    waiting := true
            if (!waiting && !pending.Length) || A_TickCount >= deadline
                return urls
            ; Let browsers finish creating their accessibility trees before the first query.
            Sleep(pending.Length ? 2200 : 180)
        }
    }

    static Pending(pages, matched, attempts, now) {
        held := Map(), warm := Map(), batch := []
        for i, w in pages {
            exe := StrLower(w.exe)
            if matched[i].live || (attempts.Has(i) && (!attempts[i] || now - attempts[i] >= 5000))
                warm[exe] := true
            else if attempts.Has(i)
                held[exe] := true
        }
        for i, w in pages {
            exe := StrLower(w.exe)
            if matched[i].live || attempts.Has(i) || (!warm.Has(exe) && held.Has(exe))
                continue
            batch.Push(i)
            held[exe] := true
        }
        return batch
    }

    ; Only launch the registered browser. No path or command is read from the arrangement file.
    static Path(exe) {
        if exe != "chrome.exe" && exe != "firefox.exe"
            return ""
        for hive in ["HKCU", "HKLM"] {
            path := Trim(RegRead(hive "\Software\Microsoft\Windows\CurrentVersion\App Paths\" exe, , ""), '"')
            if RegExMatch(path, "i)^[a-z]:\\") && !InStr(path, '"') && FileExist(path) {
                SplitPath(path, &name)
                if name = exe
                    return path
            }
        }
        sub := exe = "chrome.exe" ? "\Google\Chrome\Application\" : "\Mozilla Firefox\"
        for base in [A_ProgramFiles, EnvGet("ProgramFiles(x86)"), EnvGet("LOCALAPPDATA")]
            if base != "" && FileExist(base sub exe)
                return base sub exe
        return ""
    }

    static Launch(w) {
        if !(url := this.Page(w)) || !(path := this.Path(w.exe))
            return false
        args := (w.exe = "chrome.exe" ? "--new-window " : "-new-window ") '"' url '"'
        ; Use Explorer's desktop shell so a browser started by an elevated script runs as the desktop user.
        if A_IsAdmin {
            desktop := ComObject("Shell.Application").Windows.Item(ComValue(19, 8))
            browser := ComObjQuery(desktop, "{4C96BE40-915C-11CF-99D3-00AA004AE837}", "{000214E2-0000-0000-C000-000000000046}")
            ComCall(15, browser, "ptr*", view := ComValue(13, 0))
            NumPut("int64", 0x20400, "int64", 0x46000000000000C0, iid := Buffer(16))
            ComCall(15, view, "uint", 0, "ptr", iid, "ptr*", folder := ComValue(9, 0))
            folder.Application.ShellExecute(path, args)
        } else
            Run('"' path '" ' args)
        return true
    }

    ; Links can contain tokens. Keep the full URL in a user-scoped DPAPI blob, also in .bak files.
    static Seal(url) {
        data := Buffer(StrPut(url, "UTF-8"))
        StrPut(url, data, "UTF-8")
        blob := this._Protect(data, false)
        hex := ""
        loop blob.Size
            hex .= Format("{:02X}", NumGet(blob, A_Index - 1, "uchar"))
        return hex
    }

    static Unseal(hex) {
        if StrLen(hex) > 65536 || Mod(StrLen(hex), 2) || !RegExMatch(hex, "i)^[0-9a-f]+$")
            return ""
        try {
            blob := Buffer(StrLen(hex) // 2)
            loop blob.Size
                NumPut("uchar", Integer("0x" SubStr(hex, A_Index * 2 - 1, 2)), blob, A_Index - 1)
            data := this._Protect(blob, true)
            url := StrGet(data, data.Size, "UTF-8")
            if this.Valid(url)
                return url
        }
        return ""
    }

    static _Protect(data, decrypt) {
        src := Buffer(2 * A_PtrSize, 0), dst := Buffer(src.Size, 0)
        NumPut("uint", data.Size, src), NumPut("ptr", data.Ptr, src, A_PtrSize)
        fn := decrypt ? "CryptUnprotectData" : "CryptProtectData"
        if !DllCall("crypt32\" fn, "ptr", src, "ptr", 0, "ptr", 0, "ptr", 0, "ptr", 0, "uint", 1, "ptr", dst)
            throw OSError()
        p := NumGet(dst, A_PtrSize, "ptr")
        try {
            out := Buffer(NumGet(dst, "uint"))
            DllCall("RtlMoveMemory", "ptr", out, "ptr", p, "uptr", out.Size)
            return out
        } finally DllCall("LocalFree", "ptr", p)
    }
}
