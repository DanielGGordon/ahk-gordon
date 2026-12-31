#Requires AutoHotkey v2.0
; Standalone AutoHotkey v2 clipboard history. Double-click this file to use Win+V.
; Search also finds text inside pictures. Ctrl+O pastes that text.
; When included, the caller chooses the shortcut and starts capture.
if A_LineFile = A_ScriptFullPath
    ClipboardHistory.Start("#v")

class ClipboardHistory {
    static Limit := 500, RecentHours := 12, MaxBytes := 4 * 1024 * 1024
    static ImageBytes := 48 * 1024 * 1024, TotalBytes := 160 * 1024 * 1024
    static PinDir := EnvGet("LOCALAPPDATA") "\ahk-gordon\pins"
    static RestartFile := EnvGet("LOCALAPPDATA") "\ahk-gordon\clipboard-restart.dat", RestartMs := 1000
    static Items := [], Paused := false, Sequence := 0
    static Loading := true, Pending := 0
    static Panel := 0, Placed := 0, Target := 0, Rows := [], Matches := [], Cur := 1, Top := 1
    static Combining := false, Serial := 0
    static Reading := 0, Wanted := 0, ReadTimer := ObjBindMethod(this, "ReadNext")

    static Start(hk) {
        ; Use the keyboard hook so the shell never receives its reserved Win+V.
        this.Key := hk
        Hotkey((SubStr(hk, 1, 1) = "$" ? "" : "$") hk, (*) => ClipboardHistory.Toggle())
        this.Sequence := this.Seq()
        A_TrayMenu.Insert("1&", "Pause clipboard history", (*) => ClipboardHistory.PauseCapture())
        OnExit(ObjBindMethod(this, "Exiting"))
        ; Large clips can take a moment to decrypt. Finish installing the other
        ; hotkeys first. An early Win+V waits for the loaded list.
        if FileExist(this.PinDir "\*.pin") || FileExist(this.RestartFile)
            SetTimer(ObjBindMethod(this, "FinishStart"), -1)
        else
            this.FinishStart()
    }

    static FinishStart() {
        this.LoadPins()
        this.LoadRestart()
        OnClipboardChange(ObjBindMethod(this, "Changed"))
        if this.Seq() != this.Sequence
            this.Changed(1)
        ; From here on, Exiting can save the list again. Until then it leaves the file alone.
        this.Loading := false
        try FileDelete(this.RestartFile)
        if this.Pending && WinActive(this.Pending)
            this.Toggle()
        this.Pending := 0
    }

    static LoadPins() {
        files := ""
        loop files this.PinDir "\*.pin", "F"
            files .= A_LoopFileFullPath Chr(10)
        failed := false, used := 0
        for path in StrSplit(Sort(files, "R"), Chr(10)) {
            if path = "" || this.Items.Length >= this.Limit
                continue
            try {
                if FileGetSize(path) > Max(this.MaxBytes, this.ImageBytes) + 4096
                    throw Error("Pin too large")
                clip := ClipboardClip.Unpack(ClipboardClip.Protect(FileRead(path, "RAW"), true))
                if used + clip.Size > this.TotalBytes
                    throw Error("Pins exceed memory budget")
                used += clip.Size
                clip.File := path
                ; Pin names start with a UTC time: when copied, or when pinned in older versions.
                clip.Time := RegExMatch(path, "\\(\d{14})-[^\\]*$", &m) && IsTime(m[1]) ? m[1]
                    : DateAdd(FileGetTime(path), DateDiff(A_NowUTC, A_Now, "s"), "s")
                ; Older pins have a tick count in this position. New pins store copy order.
                if RegExMatch(path, "\\[0-9]{14}-([0-9]{1,15})-[0-9]+\.pin$", &seq)
                    clip.Order := Integer(seq[1])
                this.Serial := Max(this.Serial, clip.Order)
                this.Insert(clip)
            } catch
                failed := true
        }
        if failed
            this.Warn("Some saved pins could not be read. Their files were left in place.")
    }

    ; A restart (Reload, an update, a second launch, or a start that failed and is rolled back) hands the
    ; unpinned clips to the next instance. Any other exit forgets them. Install.ahk closes the script with
    ; the same message as the tray's Exit, so it first marks the window with ahk-gordon.restart.
    static Exiting(reason, code) {
        if this.Loading
            return 0
        try FileDelete(this.RestartFile)
        if reason = "Reload" || reason = "Single" || code
            || DllCall("GetProp", "ptr", A_ScriptHwnd, "str", "ahk-gordon.restart", "ptr")
            try this.SaveRestart()
        return 0
    }

    ; The key (DPAPI), then copy time, order, byte count, tag and encrypted data for each clip, newest first.
    ; The next instance waits only about 2 s for this one, so stop after RestartMs and leave out the oldest.
    static SaveRestart() {
        Critical()
        started := A_TickCount, tmp := this.RestartFile ".tmp"
        try {
            for clip in this.Items {
                if clip.File
                    continue
                if A_TickCount - started > this.RestartMs
                    break
                if !IsSet(f) {
                    SplitPath(tmp,, &dir)
                    DirCreate(dir)
                    seal := ClipboardSeal(), key := ClipboardClip.Protect(seal.Key)
                    f := FileOpen(tmp, "w", "UTF-8-RAW")
                    f.WriteUInt(key.Size), f.RawWrite(key)
                }
                data := clip.Pack(true), tag := seal.Encrypt(data)
                f.WriteInt64(Integer(clip.Time)), f.WriteInt64(clip.Order), f.WriteUInt(data.Size), f.RawWrite(tag)
                if f.RawWrite(data) != data.Size
                    throw Error("Failed to write clipboard history")
            }
            if IsSet(f) {
                f.Close()
                FileMove(tmp, this.RestartFile, true)
            }
        } finally {
            if IsSet(f)
                f.Close()
            if FileExist(tmp)
                FileDelete(tmp)
        }
    }

    static LoadRestart() {
        if !FileExist(this.RestartFile)
            return
        try {
            f := FileOpen(this.RestartFile, "r")
            f.Pos := 0 ; the first bytes are data, even if they look like a byte order mark
            Read(size) {
                if !size || size > f.Length - f.Pos
                    throw Error("Invalid clipboard history")
                data := Buffer(size)
                f.RawRead(data)
                return data
            }
            seal := ClipboardSeal(ClipboardClip.Protect(Read(f.ReadUInt()), true))
            while !f.AtEOF {
                time := String(f.ReadInt64()), order := f.ReadInt64(), size := f.ReadUInt()
                if !IsTime(time)
                    throw Error("Invalid clipboard history")
                tag := Read(16), data := Read(size)
                seal.Decrypt(data, tag)
                clip := ClipboardClip.Unpack(data)
                clip.Time := time, clip.Order := order
                this.Serial := Max(this.Serial, order)
                this.Insert(clip)
            }
        } catch
            this.Warn("Some clipboard history could not be restored after the restart.")
        if IsSet(f) && f
            f.Close()
        this.Trim()
    }

    static Warn(msg) => TrayTip(msg, "Clipboard history", 2)
    static Seq() => DllCall("GetClipboardSequenceNumber", "uint")

    static PauseCapture() {
        this.Paused := !this.Paused
        this.Sequence := this.Seq()
        A_TrayMenu.ToggleCheck("Pause clipboard history")
        if this.Target
            this.Refresh()
    }

    static Changed(type, retries := 5) {
        Critical()
        if !type || this.Paused || this.Sequence = this.Seq()
            return
        if !DllCall("OpenClipboard", "ptr", A_ScriptHwnd) {
            if retries
                SetTimer(ObjBindMethod(this, "Changed", type, retries - 1), -30)
            return
        }
        try {
            clip := ClipboardClip.Read(this.MaxBytes, this.ImageBytes)
            this.Sequence := this.Seq()
        } finally DllCall("CloseClipboard")
        if clip {
            ; A PNG-only source needs a bitmap fallback for apps such as Paint.
            if clip.Parts.Has("PNG") && !clip.Parts.Has("Bitmap")
                try clip.AddBitmap(this.ImageBytes - clip.Size) ; keep the PNG even if conversion fails
            this.Remember(clip)
            if this.Target
                this.Refresh()
        }
    }

    ; Items stay newest first, by copy time.
    static Insert(clip) {
        i := 1
        while i <= this.Items.Length && (this.Items[i].Time > clip.Time
            || (this.Items[i].Time = clip.Time && this.Items[i].Order > clip.Order))
            i++
        this.Items.InsertAt(i, clip)
        if clip.Unread()
            this.StartReading()
    }

    ; Read the text in pictures after the copy is finished, newest first and one at a time.
    static StartReading(delay := 250) {
        if !this.Reading
            SetTimer(this.ReadTimer, delay)
    }

    static NextUnread() {
        for clip in this.Items
            if clip.Unread()
                return clip
        return 0
    }

    ; Timer. Windows does the recognition on its own thread, so this only starts it and checks back.
    static ReadNext() {
        Critical()
        if !this.Reading {
            if !this.Wanted && A_TimeIdleKeyboard < 300 ; preparing a large picture takes a moment
                return
            if clip := this.Wanted || this.NextUnread()
                this.Reading := ClipboardOcr(clip)
            SetTimer(this.ReadTimer, clip ? 30 : 0)
            return
        }
        if !this.Reading.Finish()
            return
        clip := this.Reading.Clip, this.Reading := 0
        this.StartReading()
        wanted := this.Wanted = clip
        if wanted
            this.Wanted := 0
        if !this.Target || this.Combining
            return
        ; A search can gain a match. Keep the same clip selected when it does.
        shown := this.Search.Value != ""
        loop this.Rows.Length
            i := this.Top + A_Index - 1, shown := shown || this.Matches.Has(i) && this.Matches[i] = clip
        if shown
            this.Refresh(0, this.Matches.Has(this.Cur) ? this.Matches[this.Cur] : 0)
        if wanted {
            Critical("Off")
            if clip.Ocr != ""
                this.PasteText(clip.Ocr, clip.Parts.Has("Local"))
            else
                this.Hint.Text := clip.OcrNote ". Enter pastes the picture."
        }
    }

    ; Promote an exact repeat (including its pin). Never evict a pin.
    static Remember(clip) {
        clip.Order := ++this.Serial
        for i, old in this.Items {
            if old = clip || old.Same(clip) {
                this.Items.RemoveAt(i)
                old.Touch(clip.Time, clip.Order)
                clip := old
                break
            }
        }
        this.Insert(clip)
        this.Trim()
    }

    static Trim() {
        used := 0
        for item in this.Items
            used += item.Size
        i := this.Items.Length
        while i && (this.Items.Length > this.Limit || used > this.TotalBytes) {
            if !this.Items[i].File
                used -= this.Items.RemoveAt(i).Size
            i--
        }
    }

    static Toggle() {
        if this.Loading {
            this.Pending := this.Pending ? 0 : WinExist("A")
            return
        }
        if this.Target
            return this.Close()
        if !(target := WinExist("A"))
            return
        CoordMode("Caret", "Screen")
        monitor := DllCall("MonitorFromWindow", "ptr", target, "uint", 2, "ptr")
        info := Buffer(40, 0)
        NumPut("uint", 40, info)
        DllCall("GetMonitorInfo", "ptr", monitor, "ptr", info)
        left := NumGet(info, 20, "int"), top := NumGet(info, 24, "int")
        right := NumGet(info, 28, "int"), bottom := NumGet(info, 32, "int")
        if !this.Panel
            this.Build()
        this.Target := target
        this.Search.Value := ""
        this.Date.Value := A_Now
        this.Range.Value := 1
        this.Combining := false
        this.Cur := this.Top := 1
        this.Refresh()
        this.Panel.GetPos(,, &w, &h)
        if this.Placed && this.Placed.monitor = monitor
            x := this.Placed.x, y := this.Placed.y
        else if CaretGetPos(&x, &y) && (y + h + 24 <= bottom || y - h >= top)
            y := y + h + 24 <= bottom ? y + 24 : y - h - 4
        else
            x := (left + right - w) // 2, y := (top + bottom - h) // 2
        this.Panel.Show("x" Max(left, Min(x, right - w)) " y" Max(top, Min(y, bottom - h)))
        this.Search.Focus()
        SetTimer(this.WatchFocus, 80)
    }

    static Close(*) {
        SetTimer(this.WatchFocus, 0)
        this.Target := this.Wanted := 0
        this.Combining := false
        this.Panel.Hide()
        ; Don't retain deleted previews or filter text in hidden controls.
        this.Matches := []
        this.Search.Value := ""
        for row in this.Rows
            row.body.Text := "", row.pic.Value := ""
    }

    static Escape(*) => this.Combining ? this.ToggleCombine() : this.Close()

    ; Plain keys belong to the date and range controls while one of them has focus.
    static ListKeys() {
        if !WinActive(this.Panel.Hwnd)
            return false
        ctrl := this.Panel.FocusedCtrl
        return !(ctrl && (ctrl = this.Range || ctrl = this.Date))
    }

    ; After a dropdown closes, let it finish its own work before moving the focus.
    static FocusSearch(*) {
        SetTimer(() => ClipboardHistory.Target && ClipboardHistory.Search.Focus(), -1)
    }

    static PickDate(*) {
        this.Range.Value := 2
        this.Refresh(1)
    }

    ; Let Windows move this borderless panel by its header. Buttons, search and
    ; other interactive controls receive their own mouse messages.
    static DragHeader(wParam, lParam, msg, hwnd) {
        if hwnd != this.Panel.Hwnd && hwnd != this.Title.Hwnd && hwnd != this.Count.Hwnd
            return
        ControlGetPos(, &searchTop,,, this.Search.Hwnd)
        if hwnd = this.Panel.Hwnd && ((lParam >> 16) & 0xFFFF) >= searchTop
            return
        DllCall("ReleaseCapture")
        PostMessage(0xA1, 2, DllCall("GetMessagePos", "uint"),, this.Panel.Hwnd) ; WM_NCLBUTTONDOWN, HTCAPTION
        return 0
    }

    static RememberPosition(wParam, lParam, msg, hwnd) {
        if hwnd != this.Panel.Hwnd
            return
        WinGetPos(&x, &y,,, hwnd)
        this.Placed := {x: x, y: y, monitor: DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 2, "ptr")}
    }

    static Build() {
        g := this.Panel := Gui("+AlwaysOnTop -Caption +ToolWindow +Border", "Clipboard history")
        ; The calendar can be its own window. GA_ROOTOWNER leads back to the panel.
        this.WatchFocus := () => DllCall("GetAncestor", "ptr", WinExist("A"), "uint", 3, "ptr") = g.Hwnd
            || ClipboardHistory.Close()
        g.OnEvent("Escape", ObjBindMethod(this, "Escape"))
        g.OnEvent("Close", ObjBindMethod(this, "Close"))
        g.BackColor := "F3F5F8"
        g.SetFont("s14 w600 c16243B", "Segoe UI")
        this.Title := g.AddText("x16 y12 w176 h29", "Clipboard")
        g.SetFont("s10 w400 c36526F")
        this.Count := g.AddText("x306 y18 w154 h22 Right")
        g.AddButton("x470 y11 w90 h29", "Clear all").OnEvent("Click", ObjBindMethod(this, "Clear"))
        this.Search := g.AddEdit("x16 y49 w248 h28 -Multi")
        SendMessage(0x1501, 1, StrPtr("Search text and pictures"), this.Search) ; EM_SETCUEBANNER
        this.Search.OnEvent("Change", (*) => ClipboardHistory.Refresh(1))
        this.Range := g.AddDropDownList("x272 y49 w160 Choose1",
            ["Last " this.RecentHours " hours", "On date", "All time"])
        this.Range.OnEvent("Change", (*) => ClipboardHistory.Refresh(1))
        this.Range.OnCommand(8, ObjBindMethod(this, "FocusSearch")) ; CBN_CLOSEUP
        this.Date := g.AddDateTime("x440 y49 w120 h28", "MMM d, yyyy")
        this.Date.OnEvent("Change", ObjBindMethod(this, "PickDate"))
        this.Date.OnNotify(-753, ObjBindMethod(this, "FocusSearch")) ; DTN_CLOSEUP
        loop 4 {
            i := A_Index, y := 87 + (i - 1) * 77
            bar := g.AddText("x16 y" y " w4 h70")
            bg := g.AddText("x20 y" y " w540 h70")
            g.SetFont("s9 w600 c205F94")
            label := g.AddText("x30 y" (y + 8) " w335 h19 +0x4080")
            g.SetFont("s10 w400 c16243B")
            body := g.AddText("x30 y" (y + 32) " w520 h35 +0x80") ; two whole lines
            pic := g.AddPicture("x30 y" (y + 5) " w110 h60")
            copyBtn := g.AddButton("x374 y" (y + 4) " w54 h26", "Copy")
            pin := g.AddButton("x433 y" (y + 4) " w54 h26")
            del := g.AddButton("x492 y" (y + 4) " w60 h26", "Delete")
            ; The full-width background must stay mouse-transparent. A Click
            ; handler there would intercept clicks meant for the three buttons.
            for ctrl in [bar, label, body, pic]
                ctrl.OnEvent("Click", ObjBindMethod(this, "Click", i, "paste"))
            copyBtn.OnEvent("Click", ObjBindMethod(this, "Click", i, "copy"))
            pin.OnEvent("Click", ObjBindMethod(this, "Click", i, "pin"))
            del.OnEvent("Click", ObjBindMethod(this, "Click", i, "delete"))
            this.Rows.Push({bar: bar, bg: bg, label: label, body: body, pic: pic, copyBtn: copyBtn, pin: pin, del: del})
        }
        this.Empty := g.AddText("x22 y196 w532 h58 Center")
        this.Plain := g.AddButton("x16 y399 w248 h30", "Paste as plain text")
        this.Plain.OnEvent("Click", (*) => ClipboardHistory.Action(ClipboardHistory.PlainAction))
        this.PasteButton := g.AddButton("x273 y399 w188 h30", "Paste")
        this.PasteButton.OnEvent("Click", (*) => ClipboardHistory.Action("paste"))
        this.CloseButton := g.AddButton("x470 y399 w90 h30", "Close")
        this.CloseButton.OnEvent("Click", ObjBindMethod(this, "Close"))
        ; Ctrl+B swaps that button row for these numbers.
        this.Digits := []
        loop 9 {
            digit := g.AddButton("Hidden x" (16 + (A_Index - 1) * 61) " y399 w56 h30", A_Index)
            digit.OnEvent("Click", ObjBindMethod(this, "Combine", A_Index))
            this.Digits.Push(digit)
        }
        g.SetFont("s9 c50637A")
        this.Hint := g.AddText("x16 y440 w544 h22 Center")
        g.Show("Hide w576 h468")
        OnMessage(0x201, ObjBindMethod(this, "DragHeader")) ; WM_LBUTTONDOWN
        OnMessage(0x232, ObjBindMethod(this, "RememberPosition")) ; WM_EXITSIZEMOVE
        HotIfWinActive("ahk_id " g.Hwnd)
        try {
            for key, step in Map("^Home", -this.Limit, "^End", this.Limit)
                Hotkey(key, ObjBindMethod(this, "Move", step))
            for key, action in Map("^Enter", "plain", "^NumpadEnter", "plain", "^p", "pin", "^o", "ocr")
                Hotkey(key, ObjBindMethod(this, "Action", action))
            Hotkey("^+Delete", ObjBindMethod(this, "Clear"))
            Hotkey("^b", ObjBindMethod(this, "ToggleCombine"))
            HotIf((*) => ClipboardHistory.ListKeys())
            for key, step in Map("Up", -1, "Down", 1, "WheelUp", -1, "WheelDown", 1, "PgUp", -4, "PgDn", 4)
                Hotkey(key, ObjBindMethod(this, "Move", step))
            for key, action in Map("Enter", "paste", "NumpadEnter", "paste", "Delete", "delete")
                Hotkey(key, ObjBindMethod(this, "Action", action))
            HotIf((*) => ClipboardHistory.Combining && ClipboardHistory.ListKeys())
            loop 9 {
                Hotkey(String(A_Index), ObjBindMethod(this, "Combine", A_Index))
                Hotkey("Numpad" A_Index, ObjBindMethod(this, "Combine", A_Index))
            }
        } finally HotIf()
    }

    static Refresh(cur := 0, keep := 0) {
        q := this.Search.Value
        range := this.Range.Value, day := SubStr(this.Date.Value, 1, 8)
        since := DateAdd(A_NowUTC, -this.RecentHours, "h")
        this.Matches := [], outside := 0
        for clip in this.Items {
            if q != "" && !InStr(clip.Text, q) && !InStr(clip.Kind, q) && !InStr(clip.OcrLine(), q)
                continue
            if range = 3 || (range = 2 ? SubStr(clip.LocalTime(), 1, 8) = day : clip.Time >= since) {
                this.Matches.Push(clip)
                if clip = keep
                    cur := this.Matches.Length
            } else
                outside++
        }
        n := this.Matches.Length
        if outside
            this.Empty.Text := (q != "" ? "No matching clips" : "No clips")
                . (range = 2 ? " on this date." : " in the last " this.RecentHours " hours.") Chr(10)
                . "Choose All time to see " outside (outside = 1 ? " other clip." : " other clips.")
        else
            this.Empty.Text := q != "" ? "No matching clips." : this.Paused ? "Capture paused in the tray menu." :
                "Nothing copied yet." Chr(10) "Copy text or an image to see it here."
        if q != "" && this.NextUnread()
            this.Empty.Text .= Chr(10) "Still reading the text in pictures…"
        for ctrl in [this.Plain, this.PasteButton, this.CloseButton]
            ctrl.Visible := !this.Combining
        for i, ctrl in this.Digits
            ctrl.Visible := this.Combining, ctrl.Enabled := i <= n
        this.Cur := cur ? cur : this.Cur
        this.Move(0)
    }

    static Move(step, *) {
        n := this.Matches.Length
        this.Cur := Max(1, Min(n, this.Cur + step))
        this.Top := Max(1, this.Cur - 3, Min(this.Top, this.Cur, n - 3))
        this.Count.Text := this.Paused ? "Paused" : n ? this.Cur " of " n : ""
        this.Empty.Visible := !n
        this.PasteButton.Enabled := !!n
        clip := n ? this.Matches[this.Cur] : 0
        if this.Wanted != clip
            this.Wanted := 0
        image := clip && clip.Kind = "Image", picture := image && clip.Text = ""
        this.PlainAction := picture ? "ocr" : "plain"
        this.Plain.Text := !picture ? "Paste as plain text" : clip.OcrNote != "" ? clip.OcrNote : "Paste text from picture"
        this.Plain.Enabled := picture ? clip.OcrNote = "" : clip && clip.Text != ""
        this.Hint.Text := this.Combining
            ? "Press 1–9 to paste that many clips as plain text, oldest first     Esc  Cancel"
            : this.Wanted ? "Reading the text in this picture…"
            : picture ? "Enter  Paste picture     Ctrl+O  Paste its text     Ctrl+P  Pin     Del  Delete"
            : image ? "Enter  Paste     Ctrl+Enter  Plain text     Ctrl+O  Text in picture     Ctrl+P  Pin"
            : "Enter  Paste     Ctrl+Enter  Plain text     Ctrl+B  Combine     Ctrl+P  Pin     Del  Delete"
        for i, row in this.Rows {
            index := this.Top + i - 1
            if index > n {
                for _, ctrl in row.OwnProps()
                    ctrl.Visible := false
                row.body.Text := "", row.pic.Value := ""
                continue
            }
            clip := this.Matches[index], selected := index = this.Cur
            color := selected ? "DDEEFF" : "FFFFFF"
            row.bar.Opt("+Background" (selected ? "0067BD" : color))
            for ctrl in [row.bg, row.label, row.body]
                ctrl.Opt("+Background" color)
            row.label.Text := (this.Combining && index <= 9 ? index ".  " : "") clip.Kind
                . " • " clip.When() (clip.File ? " • Pinned" : "")
            preview := clip.Preview(this.Search.Value)
            row.body.Text := preview != "" ? preview : "Paste " StrLower(clip.Kind)
            row.pin.Text := clip.File ? "Unpin" : "Pin"
            thumb := clip.Thumbnail()
            row.pic.Visible := false
            row.pic.Value := ""
            if thumb {
                b := clip.Parts["Bitmap"]
                w := NumGet(b, 4, "int"), h := Abs(NumGet(b, 8, "int"))
                ratio := Min(110 / w, 60 / h)
                tw := Max(1, Round(w * ratio)), th := Max(1, Round(h * ratio))
                row.pic.Move(30 + (110 - tw) // 2, 92 + (i - 1) * 77 + (60 - th) // 2, tw, th)
                row.pic.Value := "HBITMAP:" thumb
                if preview = ""
                    row.body.Text := w " × " h Chr(10) (clip.Unread() ? "Reading text…" : clip.OcrNote)
                row.pic.Visible := true
            }
            row.body.Move(thumb ? 150 : 30,, thumb ? 400 : 520)
            row.label.Move(thumb ? 150 : 30,, thumb ? 215 : 335)
            for ctrl in [row.bar, row.bg, row.label, row.body, row.copyBtn, row.pin, row.del]
                ctrl.Visible := true, ctrl.Redraw()
        }
    }

    static Click(i, action, *) {
        this.Wanted := 0
        this.Cur := this.Top + i - 1
        this.Action(action)
    }

    static Clear(*) {
        keep := []
        for clip in this.Items
            if clip.File
                keep.Push(clip)
        this.Items := keep
        this.Refresh(1)
        this.Search.Focus()
    }

    static Action(action, *) {
        if !this.Target || !this.Matches.Has(this.Cur)
            return
        clip := this.Matches[this.Cur]
        if action = "paste" || action = "plain"
            return this.Paste(clip, action = "plain")
        if action = "copy" {
            try this.PutOnClipboard(clip)
            catch
                return this.Warn("Could not copy this clip.")
            return this.Close()
        }
        if action = "ocr"
            return this.PasteOcr(clip)
        try {
            if action = "pin" && !clip.File
                clip.Pin(this.PinDir)
            else
                clip.Unpin()
            if action = "delete" {
                for i, item in this.Items
                    if item = clip {
                        this.Items.RemoveAt(i)
                        break
                    }
            }
        } catch {
            this.Warn("Could not update saved pins. Check access to " this.PinDir ".")
        }
        this.Refresh()
        this.Search.Focus()
    }

    static ToggleCombine(*) {
        if !this.Target
            return
        this.Combining := !this.Combining
        this.Refresh(this.Combining ? 1 : 0) ; start at the newest clip
        this.Search.Focus()
    }

    ; Paste the newest n listed clips as one plain-text clip, oldest first. A single
    ; paste needs no Enter keys and no guess at when the target has read each clip.
    static Combine(n, *) {
        if !this.Target || !this.Combining
            return
        this.Search.Focus()
        count := this.Matches.Length
        if n > count {
            this.Hint.Text := "Only " count (count = 1 ? " clip is" : " clips are") " listed. Nothing was pasted."
            return
        }
        text := "", noUpload := false
        loop n {
            i := n - A_Index + 1, clip := this.Matches[i]
            if clip.Text = "" {
                this.Hint.Text := "Clip " i " (" StrLower(clip.Kind) ") has no text to combine. Nothing was pasted."
                return
            }
            noUpload := noUpload || clip.Parts.Has("Local")
            text .= (A_Index = 1 ? "" : Chr(13) Chr(10)) RTrim(clip.Text, Chr(13) Chr(10))
        }
        this.PasteText(text, noUpload)
    }

    ; Paste the text in a picture. If it has not been read yet, paste as soon as it has,
    ; unless the selection changes or the picker closes first.
    static PasteOcr(clip) {
        this.Search.Focus()
        if this.Combining
            return
        if clip.Kind != "Image"
            this.Hint.Text := "Ctrl+O pastes the text in a picture. Enter pastes this clip."
        else if clip.Ocr != ""
            this.PasteText(clip.Ocr, clip.Parts.Has("Local"))
        else {
            clip.OcrNote := "" ; try again, for example after adding a Windows language
            this.Wanted := clip
            this.Move(0)
            this.StartReading(10)
        }
    }

    ; "Local" keeps the source's request not to upload the clip.
    static PasteText(text, noUpload) {
        data := Buffer(StrPut(text, "UTF-16"))
        StrPut(text, data, "UTF-16")
        parts := Map("Text", data)
        if noUpload
            parts["Local"] := Buffer(4, 0)
        this.Paste(ClipboardClip(parts), false)
    }

    ; Neither Copy nor Paste should re-record a clip or change its timestamp.
    static PutOnClipboard(clip, plain := false) {
        prev := A_IsCritical
        Critical()
        try {
            A_Clipboard := ClipboardAll(clip.Pack(false, plain, true))
            this.Sequence := this.Seq()
        } finally Critical(prev)
    }

    static Paste(clip, plain) {
        target := this.Target
        if plain && clip.Text = ""
            return
        if !WinActive(this.Panel.Hwnd) || !WinExist(target)
            return this.Close()
        this.Close()
        try {
            WinActivate(target)
            if !WinWaitActive(target,, 0.5)
                return this.Warn("The original window is no longer active.")
            this.PutOnClipboard(clip, plain)
            if WinActive(target)
                SendInput("^v")
        } catch {
            this.Warn("Could not paste into the original window.")
        }
    }
}

; One clip. Keep just the formats we can replay, under stable names. Registered format
; numbers (HTML, RTF, etc.) can change at the next sign-in. Never render HTML as a page.
class ClipboardClip {
    static Formats := Map("Text", 13, "HTML", this.Format("HTML Format"),
        "RTF", this.Format("Rich Text Format"), "PNG", this.Format("PNG"), "Bitmap", 8) ; CF_UNICODETEXT, CF_DIB
    static Exclude := this.Format("ExcludeClipboardContentFromMonitorProcessing")
    static Allow := this.Format("CanIncludeInClipboardHistory")
    static NoUpload := this.Format("CanUploadToCloudClipboard")
    static Format(name) => DllCall("RegisterClipboardFormat", "str", name, "uint")

    __New(parts) {
        this.Parts := parts
        this.Size := 0
        for _, data in parts
            this.Size += data.Size
        this.File := ""
        this.Time := A_NowUTC, this.Order := 0 ; when copied and order within that second
        this.Text := parts.Has("Text") ? StrGet(parts["Text"], parts["Text"].Size // 2, "UTF-16") : ""
        this.Ocr := this.OcrNote := "" ; text found in a picture, or why there is none. Kept in memory only.
        this.Kind := parts.Has("Bitmap") || parts.Has("PNG") ? "Image" : parts.Has("HTML") ? "HTML" : parts.Has("RTF") ? "Rich text" : "Text"
    }

    ; A picture that came with its own text is read only on request.
    Unread() => this.Kind = "Image" && this.Text = "" && this.Ocr = "" && this.OcrNote = ""

    OcrLine() => StrReplace(this.Ocr, Chr(13) Chr(10), " ")

    ; For text found in a picture, start near the search match.
    Preview(q) {
        if this.Text != "" || this.Ocr = ""
            return RegExReplace(SubStr(this.Text, 1, 180), "\s+", " ")
        text := this.OcrLine()
        at := q = "" ? 0 : InStr(text, q)
        return at > 40 ? "…" SubStr(text, at - 20, 180) : SubStr(text, 1, 180)
    }

    ; Use the time zone rules for that date, so daylight saving changes don't shift it.
    LocalTime() {
        utc := Buffer(16, 0), out := Buffer(16, 0), t := this.Time
        NumPut("ushort", Integer(SubStr(t, 1, 4)), "ushort", Integer(SubStr(t, 5, 2)), "ushort", 0,
            "ushort", Integer(SubStr(t, 7, 2)), "ushort", Integer(SubStr(t, 9, 2)),
            "ushort", Integer(SubStr(t, 11, 2)), "ushort", Integer(SubStr(t, 13, 2)), utc)
        if !DllCall("SystemTimeToTzSpecificLocalTime", "ptr", 0, "ptr", utc, "ptr", out)
            throw OSError()
        return Format("{:04}{:02}{:02}{:02}{:02}{:02}", NumGet(out, 0, "ushort"), NumGet(out, 2, "ushort"),
            NumGet(out, 6, "ushort"), NumGet(out, 8, "ushort"), NumGet(out, 10, "ushort"), NumGet(out, 12, "ushort"))
    }

    When() {
        t := this.LocalTime(), day := SubStr(t, 1, 8)
        date := day = SubStr(A_Now, 1, 8) ? "Today" : day = SubStr(DateAdd(A_Now, -1, "d"), 1, 8) ? "Yesterday"
            : FormatTime(t, SubStr(t, 1, 4) = A_Year ? "MMM d" : "MMM d, yyyy")
        return date " " FormatTime(t, "Time")
    }

    ; Copied again. A pin keeps its time in the file name, so rename it to match.
    Touch(time, order) {
        this.Time := time, this.Order := order
        if this.File = ""
            return
        path := RegExReplace(this.File, "\\\d{14}-\d+(-[^\\]*)$", "\" time "-" Format("{:015}", order) "$1")
        if path != this.File
            try FileMove(this.File, path), this.File := path
    }

    ; Called with the clipboard open. Reject over-limit data before allocating a copy.
    static ReadBytes(id, limit) {
        h := DllCall("GetClipboardData", "uint", id, "ptr")
        n := h ? DllCall("GlobalSize", "ptr", h, "uptr") : 0
        if !n || n > limit || !(p := DllCall("GlobalLock", "ptr", h, "ptr"))
            return 0
        try {
            data := Buffer(n)
            DllCall("RtlMoveMemory", "ptr", data, "ptr", p, "uptr", n)
            return data
        } finally DllCall("GlobalUnlock", "ptr", h)
    }

    static Available(id) => DllCall("IsClipboardFormatAvailable", "uint", id)

    static Allowed(id) {
        if !this.Available(id)
            return true
        flag := this.ReadBytes(id, 64)
        return flag && flag.Size >= 4 && NumGet(flag, "uint") = 1
    }

    static Read(limit, imageLimit) {
        if this.Available(this.Exclude) || !this.Allowed(this.Allow) || this.Available(15) ; CF_HDROP
            return 0
        parts := Map()
        if this.Available(8) || this.Available(this.Formats["PNG"])
            limit := imageLimit
        for name, id in this.Formats {
            if !this.Available(id)
                continue
            data := this.ReadBytes(id, limit)
            if !data && name = "Bitmap" && parts.Has("PNG")
                continue
            if !data
                return 0
            parts[name] := data
            limit -= data.Size
        }
        if !parts.Count
            return 0
        if !this.Allowed(this.NoUpload)
            parts["Local"] := Buffer(4, 0)
        clip := ClipboardClip(parts)
        return clip.Text = "" && parts.Count = 1 + parts.Has("Local") && parts.Has("Text") ? 0 : clip
    }

    Same(other) {
        if this.Parts.Count != other.Parts.Count
            return false
        for name, data in this.Parts {
            if !other.Parts.Has(name) || (b := other.Parts[name]).Size != data.Size
                return false
            if DllCall("msvcrt\memcmp", "ptr", data, "ptr", b, "uptr", data.Size, "cdecl int")
                return false
        }
        return true
    }

    ; Use AHK's ClipboardAll layout (format, byte count, bytes, ..., 0). On disk
    ; the format is an index into Names, so never reorder this list.
    static Names := ["Text", "HTML", "RTF", "Bitmap", "Local", "PNG"]
    Pack(forDisk, plain := false, replay := false) {
        n := replay ? 16 : 4
        for name, data in this.Parts
            if !plain || name = "Text" || name = "Local"
                n += 8 + data.Size
        buf := Buffer(n, 0), pos := 0
        for i, name in ClipboardClip.Names {
            if !this.Parts.Has(name) || plain && name != "Text" && name != "Local"
                continue
            data := this.Parts[name]
            id := forDisk ? i : name = "Local" ? ClipboardClip.NoUpload : ClipboardClip.Formats[name]
            NumPut("uint", id, "uint", data.Size, buf, pos)
            DllCall("RtlMoveMemory", "ptr", buf.Ptr + pos + 8, "ptr", data, "uptr", data.Size)
            pos += 8 + data.Size
        }
        ; Keep replays out of Windows' history and cloud clipboard, even if enabled.
        if replay {
            NumPut("uint", ClipboardClip.Exclude, "uint", 4, "uint", 1, buf, pos)
            pos += 12
        }
        return buf
    }

    static Unpack(buf) {
        parts := Map(), pos := 0
        while (id := NumGet(buf, pos, "uint")) {
            n := NumGet(buf, pos + 4, "uint")
            if !n || pos + 8 + n > buf.Size - 4
                throw Error("Invalid clipboard pin")
            data := Buffer(n)
            DllCall("RtlMoveMemory", "ptr", data, "ptr", buf.Ptr + pos + 8, "uptr", n)
            parts[this.Names[id]] := data
            pos += 8 + n
        }
        if pos + 4 != buf.Size || parts.Count <= parts.Has("Local")
            throw Error("Empty clipboard pin")
        return ClipboardClip(parts)
    }

    ; Windows DPAPI, scoped to the current user. DATA_BLOB has pointer-sized alignment.
    static Protect(data, decrypt := false) {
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

    Pin(dir) {
        DirCreate(dir)
        path := dir "\" this.Time "-" Format("{:015}", this.Order) "-" Random(100000, 999999) ".pin"
        data := ClipboardClip.Protect(this.Pack(true))
        try {
            f := FileOpen(path ".tmp", "w", "UTF-8-RAW")
            if f.RawWrite(data) != data.Size
                throw Error("Failed to write clipboard pin")
            f.Close()
            FileMove(path ".tmp", path)
            this.File := path
        } finally {
            if IsSet(f)
                f.Close()
            if FileExist(path ".tmp")
                FileDelete(path ".tmp")
        }
    }

    Unpin() {
        if this.File != "" && FileExist(this.File)
            FileDelete(this.File)
        this.File := ""
    }

    static GdiPlus() {
        static token := 0
        if !token {
            startup := Buffer(24, 0)
            NumPut("uint", 1, startup)
            DllCall("LoadLibrary", "str", "gdiplus", "ptr")
            if DllCall("gdiplus\GdiplusStartup", "ptr*", &token, "ptr", startup, "ptr", 0)
                return 0
            OnExit((*) => (DllCall("gdiplus\GdiplusShutdown", "ptr", token), 0))
        }
        return token
    }

    ; Decode PNG-only copies after releasing the clipboard. Keep the original
    ; PNG (including transparency) and add CF_DIB for bitmap-only paste targets.
    AddBitmap(limit) {
        png := this.Parts["PNG"]
        if png.Size < 33 || NumGet(png, "int64") != 0x0A1A0A0D474E5089 || NumGet(png, 12, "uint") != 0x52444849
            return
        ; PNG dimensions are big endian.
        w := h := 0
        loop 4 {
            w := (w << 8) | NumGet(png, 15 + A_Index, "uchar")
            h := (h << 8) | NumGet(png, 19 + A_Index, "uchar")
        }
        if !w || !h || w > 32768 || h > 32768 || 40 + w * h * 4 > limit
            return
        if !ClipboardClip.GdiPlus()
            return
        stream := DllCall("shlwapi\SHCreateMemStream", "ptr", png, "uint", png.Size, "ptr")
        if !stream
            return
        image := 0
        try {
            if DllCall("gdiplus\GdipCreateBitmapFromStream", "ptr", stream, "ptr*", &image)
                return
            dib := Buffer(40 + w * h * 4, 0)
            NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, dib)
            area := Buffer(16, 0), pixels := Buffer(16 + 2 * A_PtrSize, 0)
            NumPut("int", w, "int", h, area, 8)
            NumPut("uint", w, "uint", h, "int", w * 4, "int", 0x26200A, "ptr", dib.Ptr + 40, pixels)
            ; ImageLockModeRead | UserInputBuf, PixelFormat32bppARGB
            if DllCall("gdiplus\GdipBitmapLockBits", "ptr", image, "ptr", area, "uint", 5,
                "int", 0x26200A, "ptr", pixels)
                return
            DllCall("gdiplus\GdipBitmapUnlockBits", "ptr", image, "ptr", pixels)
            this.Parts["Bitmap"] := dib
            this.Size += dib.Size
        } finally {
            if image
                DllCall("gdiplus\GdipDisposeImage", "ptr", image)
            ObjRelease(stream)
        }
    }

    ; Give GDI a bounded, fresh BITMAPINFO for ordinary 24/32-bit DIBs.
    ; Other encodings still paste in their original form.
    Thumbnail() {
        if !this.Parts.Has("Bitmap") || (b := this.Parts["Bitmap"]).Size < 40
            return 0
        off := NumGet(b, "uint"), w := NumGet(b, 4, "int"), h := NumGet(b, 8, "int")
        bits := NumGet(b, 14, "ushort"), comp := NumGet(b, 16, "uint")
        if off < 40 || w < 1 || !h || (bits != 24 && bits != 32) || (comp && comp != 3) || NumGet(b, 32, "uint")
            return 0
        if comp = 3 && off = 40
            off += 12
        stride := ((w * bits + 31) // 32) * 4
        if (b.Size - off) // stride < Abs(h)
            return 0
        info := Buffer(40, 0)
        NumPut("uint", 40, "int", w, "int", h, "ushort", 1, "ushort", bits, info)
        dc := DllCall("GetDC", "ptr", 0, "ptr")
        try return DllCall("gdi32\CreateDIBitmap", "ptr", dc, "ptr", info, "uint", 4,
            "ptr", b.Ptr + off, "ptr", info, "uint", 0, "ptr")
        finally DllCall("ReleaseDC", "ptr", 0, "ptr", dc)
    }
}

; AES-256-GCM from Windows (CNG), in place. DPAPI needs seconds for one 4K picture, so the restart file keeps
; only this key under DPAPI. A key serves one file: the nonce counts its clips.
class ClipboardSeal {
    __New(key := 0) {
        this.Alg := this.Handle := this.Count := 0
        if !key {
            key := Buffer(32)
            this.Try("BCryptGenRandom", "ptr", 0, "ptr", key, "uint", 32, "uint", 2) ; the system's generator
        }
        this.Key := key, mode := "ChainingModeGCM"
        this.Try("BCryptOpenAlgorithmProvider", "ptr*", &alg := 0, "str", "AES", "ptr", 0, "uint", 0)
        this.Alg := alg
        this.Try("BCryptSetProperty", "ptr", alg, "str", "ChainingMode", "str", mode, "uint", StrLen(mode) * 2 + 2, "uint", 0)
        this.Try("BCryptGenerateSymmetricKey", "ptr", alg, "ptr*", &handle := 0, "ptr", 0, "uint", 0,
            "ptr", key, "uint", key.Size, "uint", 0)
        this.Handle := handle
    }

    __Delete() {
        if this.Handle
            DllCall("bcrypt\BCryptDestroyKey", "ptr", this.Handle)
        if this.Alg
            DllCall("bcrypt\BCryptCloseAlgorithmProvider", "ptr", this.Alg, "uint", 0)
    }

    Try(fn, args*) {
        if status := DllCall("bcrypt\" fn, args*)
            throw OSError(status)
    }

    Encrypt(data) {
        this.Run("BCryptEncrypt", data, tag := Buffer(16, 0))
        return tag
    }

    Decrypt(data, tag) => this.Run("BCryptDecrypt", data, tag) ; throws if the data or tag was changed

    Run(fn, data, tag) {
        nonce := Buffer(12, 0), info := Buffer(40 + 6 * A_PtrSize, 0) ; BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO
        NumPut("int64", ++this.Count, nonce)
        NumPut("uint", info.Size, "uint", 1, "ptr", nonce.Ptr, "uint", nonce.Size, info)
        NumPut("ptr", tag.Ptr, "uint", tag.Size, info, 8 + 4 * A_PtrSize)
        this.Try(fn, "ptr", this.Handle, "ptr", data, "uint", data.Size, "ptr", info, "ptr", 0, "uint", 0,
            "ptr", data, "uint", data.Size, "uint*", 0, "uint", 0)
    }
}

; Read the text in one picture with the OCR built into Windows 10 and 11 (Windows.Media.Ocr, through WinRT).
; It runs on this PC and takes the pixels from memory: no upload and no temporary file.
class ClipboardOcr {
    static MaxChars := 20000, MaxPixels := 16000000, Timeout := 20000
    static Engine := 0, MaxSide := 0

    ; Starts reading. Finish() returns true once clip.Ocr or clip.OcrNote is set.
    __New(clip) {
        this.Clip := clip, this.Operation := 0, this.Note := "", this.Started := A_TickCount
        try ClipboardOcr.Load()
        catch {
            this.Note := "Text reading is unavailable"
            return
        }
        try {
            if bitmap := this.Prepare()
                ComCall(6, ClipboardOcr.Engine, "ptr", bitmap, "ptr*", this.Operation := ComValue(13, 0)) ; RecognizeAsync
            else
                this.Note := "Picture is too large to read"
        } catch
            this.Operation := 0, this.Note := "Could not read this picture"
    }

    Finish() {
        clip := this.Clip
        if !this.Operation {
            clip.OcrNote := this.Note
            return true
        }
        try {
            info := ComObjQuery(this.Operation, "{00000036-0000-0000-C000-000000000046}") ; IAsyncInfo
            ComCall(7, info, "int*", &status := 0)
            if !status { ; still running
                if A_TickCount - this.Started < ClipboardOcr.Timeout
                    return false
                ComCall(9, info) ; Cancel
            }
            if status != 1
                throw Error("Text recognition failed")
            clip.Ocr := this.Result()
            clip.Size += StrLen(clip.Ocr) * 2
            clip.OcrNote := clip.Ocr = "" ? "No text found" : ""
        } catch
            clip.OcrNote := "Could not read this picture"
        this.Operation := 0
        return true
    }

    ; Whole lines, up to MaxChars.
    Result() {
        ComCall(8, this.Operation, "ptr*", result := ComValue(13, 0)) ; GetResults
        ComCall(6, result, "ptr*", lines := ComValue(13, 0)) ; Lines
        ComCall(7, lines, "uint*", &count := 0)
        text := ""
        loop count {
            ComCall(6, lines, "uint", A_Index - 1, "ptr*", line := ComValue(13, 0)) ; GetAt
            ComCall(7, line, "ptr*", &str := 0) ; Text
            next := (text = "" ? "" : Chr(13) Chr(10)) StrGet(DllCall("combase\WindowsGetStringRawBuffer", "ptr", str, "ptr", 0, "ptr"), "UTF-16")
            DllCall("combase\WindowsDeleteString", "ptr", str)
            if StrLen(text) + StrLen(next) > ClipboardOcr.MaxChars
                break
            text .= next
        }
        return text
    }

    static Factory(name, iid) {
        id := Buffer(16)
        DllCall("ole32\CLSIDFromString", "wstr", iid, "ptr", id, "hresult")
        DllCall("combase\WindowsCreateString", "wstr", name, "uint", StrLen(name), "ptr*", &str := 0, "hresult")
        try DllCall("combase\RoGetActivationFactory", "ptr", str, "ptr", id, "ptr*", factory := ComValue(13, 0), "hresult")
        finally DllCall("combase\WindowsDeleteString", "ptr", str)
        return factory
    }

    ; Use your Windows languages, or else any language that has text recognition installed.
    static Load() {
        if this.Engine
            return
        factory := this.Factory("Windows.Media.Ocr.OcrEngine", "{5BFFA85A-3384-3540-9940-699120D428A8}")
        ComCall(6, factory, "uint*", &side := 0) ; MaxImageDimension
        ComCall(10, factory, "ptr*", engine := ComValue(13, 0)) ; TryCreateFromUserProfileLanguages
        if !engine.Ptr {
            ComCall(7, factory, "ptr*", languages := ComValue(13, 0)) ; AvailableRecognizerLanguages
            ComCall(6, languages, "uint", 0, "ptr*", language := ComValue(13, 0)) ; GetAt. Throws if there are none.
            ComCall(9, factory, "ptr", language, "ptr*", engine) ; TryCreateFromLanguage
        }
        if !engine.Ptr
            throw Error("No text recognition language")
        this.MaxSide := side, this.Engine := engine
    }

    ; Copy the picture to a SoftwareBitmap, or return 0 if it is too large. Windows misses text
    ; close to the edge, so add a margin. One line of small text reads better at twice the size (enlarging
    ; bigger pictures doesn't help). A very long picture shrinks to the Windows limit.
    Prepare() {
        parts := this.Clip.Parts, w := h := 0
        stream := image := source := graphics := target := bits := 0
        from := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
        to := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
        try {
            ; Prefer the PNG: it has reliable transparency, which is read here on white.
            if parts.Has("PNG") && ClipboardClip.GdiPlus()
                && (stream := DllCall("shlwapi\SHCreateMemStream", "ptr", parts["PNG"], "uint", parts["PNG"].Size, "ptr"))
                && !DllCall("gdiplus\GdipCreateBitmapFromStream", "ptr", stream, "ptr*", &image) {
                DllCall("gdiplus\GdipGetImageWidth", "ptr", image, "uint*", &w)
                DllCall("gdiplus\GdipGetImageHeight", "ptr", image, "uint*", &h)
            } else if parts.Has("Bitmap") && parts["Bitmap"].Size >= 40
                w := NumGet(parts["Bitmap"], 4, "int"), h := Abs(NumGet(parts["Bitmap"], 8, "int"))
            if w < 1 || h < 1
                throw Error("Unsupported picture")
            if w * h > ClipboardOcr.MaxPixels
                return 0
            margin := 20
            scale := Min(h < 40 ? 2 : 1, (ClipboardOcr.MaxSide - 2 * margin) / Max(w, h))
            iw := Max(1, Round(w * scale)), ih := Max(1, Round(h * scale))
            tw := iw + 2 * margin, th := ih + 2 * margin, size := tw * th * 4
            info := Buffer(40, 0)
            NumPut("uint", 40, "int", tw, "int", -th, "ushort", 1, "ushort", 32, info)
            target := DllCall("gdi32\CreateDIBSection", "ptr", to, "ptr", info, "uint", 0, "ptr*", &bits, "ptr", 0, "uint", 0, "ptr")
            if !target
                throw OSError()
            oldTarget := DllCall("gdi32\SelectObject", "ptr", to, "ptr", target, "ptr")
            DllCall("gdi32\PatBlt", "ptr", to, "int", 0, "int", 0, "int", tw, "int", th, "uint", 0xFF0062) ; WHITENESS
            if image {
                DllCall("gdiplus\GdipCreateFromHDC", "ptr", to, "ptr*", &graphics)
                DllCall("gdiplus\GdipSetInterpolationMode", "ptr", graphics, "int", 7) ; high quality bicubic
                if DllCall("gdiplus\GdipDrawImageRectI", "ptr", graphics, "ptr", image,
                    "int", margin, "int", margin, "int", iw, "int", ih)
                    throw Error("Could not decode the picture")
                DllCall("gdiplus\GdipFlush", "ptr", graphics, "int", 1)
            } else {
                if !(source := this.Clip.Thumbnail()) ; a full-size GDI bitmap
                    throw Error("Unsupported picture")
                oldSource := DllCall("gdi32\SelectObject", "ptr", from, "ptr", source, "ptr")
                DllCall("gdi32\SetStretchBltMode", "ptr", to, "int", 4) ; HALFTONE
                DllCall("gdi32\StretchBlt", "ptr", to, "int", margin, "int", margin, "int", iw, "int", ih,
                    "ptr", from, "int", 0, "int", 0, "int", w, "int", h, "uint", 0xCC0020)
            }
            ; Continue the picture's corner color into the margin, so its edge doesn't look like a letter.
            brush := DllCall("gdi32\CreateSolidBrush", "uint", DllCall("gdi32\GetPixel", "ptr", to, "int", margin, "int", margin, "uint"), "ptr")
            DllCall("gdi32\ExcludeClipRect", "ptr", to, "int", margin, "int", margin, "int", margin + iw, "int", margin + ih)
            rect := Buffer(16, 0)
            NumPut("int", tw, "int", th, rect, 8)
            DllCall("FillRect", "ptr", to, "ptr", rect, "ptr", brush)
            DllCall("gdi32\DeleteObject", "ptr", brush)
            DllCall("gdi32\GdiFlush")

            ComCall(6, ClipboardOcr.Factory("Windows.Storage.Streams.Buffer", "{71AF914D-C10F-484B-BC50-14BC623B3A27}"),
                "uint", size, "ptr*", pixels := ComValue(13, 0)) ; Create
            ComCall(8, pixels, "uint", size) ; Length
            ComCall(3, ComObjQuery(pixels, "{905A0FEF-BC53-11DF-8C49-001E4FC686DA}"), "ptr*", &p := 0) ; IBufferByteAccess
            DllCall("RtlMoveMemory", "ptr", p, "ptr", bits, "uptr", size)
            ComCall(9, ClipboardOcr.Factory("Windows.Graphics.Imaging.SoftwareBitmap", "{DF0385DB-672F-4A9D-806E-C2442F343E86}"),
                "ptr", pixels, "int", 87, "int", tw, "int", th, "ptr*", bitmap := ComValue(13, 0)) ; CreateCopyFromBuffer, Bgra8
            return bitmap
        } finally {
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "ptr", graphics)
            if image
                DllCall("gdiplus\GdipDisposeImage", "ptr", image)
            if stream
                ObjRelease(stream)
            if IsSet(oldSource)
                DllCall("gdi32\SelectObject", "ptr", from, "ptr", oldSource)
            if IsSet(oldTarget)
                DllCall("gdi32\SelectObject", "ptr", to, "ptr", oldTarget)
            for obj in [source, target]
                if obj
                    DllCall("gdi32\DeleteObject", "ptr", obj)
            for dc in [from, to]
                DllCall("gdi32\DeleteDC", "ptr", dc)
        }
    }
}
