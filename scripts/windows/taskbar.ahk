#Requires AutoHotkey v2.0
; taskbar.ahk -- the taskbar's buttons left to right, and which windows each one stands for. Windows 11's
; taskbar is a XAML island whose buttons are reachable only through UI Automation; stock AutoHotkey v2 calls
; it with ComObject and ComCall, no library. Specification: docs/layouts-save-design.md section 7.
;
;   Taskbar.AppId(hwnd)        the app id the taskbar groups a window under ("" when none can be found)
;   Taskbar.Order(hwnds)       the given windows in taskbar order: {order, source: "read" | "unreadable", ms}
;   Taskbar.Buttons()          the buttons left to right: [{id, l, t}] ("" when the taskbar cannot be read)
;
; No snapping in here: it only reads.
#Include %A_LineFile%\..\..\..\lib\win32.ahk

class Taskbar {
    static UseResolver := true       ; false = the documented chain of rule 2 only (the tests switch it off)
    static LastError := ""

    static _uia := 0                 ; IUIAutomation
    static _cond := 0                ; ClassName = Taskbar.TaskListButtonAutomationPeer
    static _req := 0                 ; cache request: AutomationId, BoundingRectangle
    static _res := 0                 ; IApplicationResolver (undocumented), or 0
    static _resTries := 0

    ; Create the COM objects ahead of the first read (7.7 ms on the test VM). Optional.
    static Init() {
        try this._GetUia()
        try this._Resolver()
    }

    ; ================================================================ buttons

    ; The task list buttons of every taskbar, left to right: [{id, l, t}] with id = the AutomationId
    ; ("Appid: <id>" or "Window: 0x<hwnd>"). "" when the taskbar cannot be read.
    static Buttons() {
        out := []
        try {
            trays := []
            if h := DllCall("FindWindowW", "str", "Shell_TrayWnd", "ptr", 0, "ptr")
                trays.Push(h)
            sec := []
            for h in WinGetList("ahk_class Shell_SecondaryTrayWnd")
                sec.Push({h: h, l: (r := Win32.Rect(h)) ? r.l : 0})
            loop sec.Length - 1 {                          ; secondary taskbars left to right
                i := A_Index + 1, v := sec[i], k := i - 1
                while k >= 1 && sec[k].l > v.l
                    sec[k + 1] := sec[k], k--
                sec[k + 1] := v
            }
            for s in sec
                trays.Push(s.h)
            if !trays.Length
                throw Error("no taskbar window")
            seen := Map()
            for tray in trays {
                part := this._ReadTray(tray)
                ; sorted by left edge, then top edge (UIA returned them left to right on the VM anyway)
                loop part.Length - 1 {
                    i := A_Index + 1, v := part[i], k := i - 1
                    while k >= 1 && (part[k].l > v.l || part[k].l = v.l && part[k].t > v.t)
                        part[k + 1] := part[k], k--
                    part[k + 1] := v
                }
                for b in part
                    if !seen.Has(b.id)
                        seen[b.id] := 1, out.Push(b)
            }
        } catch as e {
            this.LastError := e.Message
            this._uia := this._cond := this._req := 0       ; made again next time (Explorer may have restarted)
            return ""
        }
        if !out.Length {
            this.LastError := "no task list button"
            return ""
        }
        return out
    }

    static _GetUia() {
        if this._uia
            return this._uia
        u := ComObject("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")   ; CUIAutomation, IUIAutomation
        v := Buffer(24, 0)
        NumPut("ushort", 8, v)                                                    ; VT_BSTR
        bstr := DllCall("oleaut32\SysAllocString", "str", "Taskbar.TaskListButtonAutomationPeer", "ptr")
        NumPut("ptr", bstr, v, 8)
        try
            ComCall(23, u, "int", 30012, "ptr", v, "ptr*", &cond := 0)            ; CreatePropertyCondition(ClassName)
        finally
            DllCall("oleaut32\SysFreeString", "ptr", bstr)
        ComCall(20, u, "ptr*", &req := 0)                                         ; CreateCacheRequest
        ComCall(3, req, "int", 30011)                                             ; AddProperty(AutomationId)
        ComCall(3, req, "int", 30001)                                             ; AddProperty(BoundingRectangle)
        this._cond := ComValue(13, cond), this._req := ComValue(13, req)         ; released when dropped
        this._uia := u
        return u
    }

    ; one cross-process call: every button under one taskbar window with its id and rectangle
    static _ReadTray(tray) {
        u := this._GetUia()
        out := []
        ComCall(6, u, "ptr", tray, "ptr*", &root := 0)                            ; ElementFromHandle
        if !root
            return out
        arr := 0
        try {
            ComCall(8, root, "int", 4, "ptr", this._cond, "ptr", this._req, "ptr*", &arr)   ; FindAllBuildCache(TreeScope_Descendants)
            if arr {
                ComCall(3, arr, "int*", &n := 0)                                  ; Length
                loop n {
                    ComCall(4, arr, "int", A_Index - 1, "ptr*", &el := 0)         ; GetElement
                    try {
                        rc := Buffer(16, 0)
                        ComCall(75, el, "ptr", rc)                                ; CachedBoundingRectangle
                        ComCall(61, el, "ptr*", &b := 0)                          ; CachedAutomationId
                        id := b ? StrGet(b, "UTF-16") : ""
                        if b
                            DllCall("oleaut32\SysFreeString", "ptr", b)
                        if id != ""
                            out.Push({id: id, l: NumGet(rc, 0, "int"), t: NumGet(rc, 4, "int")})
                    } finally
                        ObjRelease(el)
                }
            }
        } finally {
            if arr
                ObjRelease(arr)
            ObjRelease(root)
        }
        return out
    }

    ; ================================================================ app ids

    ; The id the taskbar groups a window under: the shell's own answer (IApplicationResolver, the interface
    ; the taskbar itself asks; undocumented, stable since Windows 8), else the documented chain: the window's
    ; AppUserModelID, the packaged process's, Microsoft.Windows.Explorer for a File Explorer window. "" when
    ; none of them gives one.
    static AppId(hwnd) {
        if this.UseResolver && (r := this._Resolver()) {
            try {
                if ComCall(5, r, "ptr", hwnd, "ptr*", &p := 0, "int*", &a := 0, "int*", &b := 0, "int*", &c := 0, "int") = 0 && p {
                    s := StrGet(p, "UTF-16")
                    DllCall("ole32\CoTaskMemFree", "ptr", p)
                    if s != ""
                        return s
                }
            } catch as e {
                this.LastError := e.Message
                this._res := 0                                 ; made once more next time, then rule 2 for good
            }
        }
        if s := this._WindowAumid(hwnd)
            return s
        pid := 0
        DllCall("GetWindowThreadProcessId", "ptr", hwnd, "uint*", &pid)
        if s := this._ProcessAumid(pid)
            return s
        if Win32.ClassName(hwnd) = "CabinetWClass"
            return "Microsoft.Windows.Explorer"
        return ""
    }

    static _Resolver() {
        if this._res || this._resTries >= 2
            return this._res
        this._resTries++
        try
            this._res := ComObject("{660B90C8-73A9-4B58-8CAE-355B7F55341B}", "{DE25675A-72DE-44B4-9373-05170450C140}")
        catch as e
            this.LastError := e.Message
        return this._res
    }

    static _WindowAumid(hwnd) {
        static iid := Taskbar._Guid("{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}")                ; IPropertyStore
        static key := Taskbar._PKey("{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}", 5)              ; PKEY_AppUserModel_ID
        if DllCall("shell32\SHGetPropertyStoreForWindow", "ptr", hwnd, "ptr", iid, "ptr*", &ps := 0, "int") != 0 || !ps
            return ""
        pv := Buffer(24, 0), s := ""
        try {
            if ComCall(5, ps, "ptr", key, "ptr", pv, "int") = 0 {                 ; GetValue
                if NumGet(pv, 0, "ushort") = 31                                   ; VT_LPWSTR
                    s := StrGet(NumGet(pv, 8, "ptr"), "UTF-16")
                DllCall("ole32\PropVariantClear", "ptr", pv)
            }
        } finally
            ObjRelease(ps)
        return s
    }

    static _ProcessAumid(pid) {
        h := DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr")     ; PROCESS_QUERY_LIMITED_INFORMATION
        if !h
            return ""
        len := 512, buf := Buffer(1024, 0), s := ""
        if DllCall("GetApplicationUserModelId", "ptr", h, "uint*", &len, "ptr", buf, "int") = 0
            s := StrGet(buf, "UTF-16")
        DllCall("CloseHandle", "ptr", h)
        return s
    }

    static ProcessPath(pid) {
        h := DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr")
        if !h
            return ""
        len := 1024, buf := Buffer(2048, 0), s := ""
        if DllCall("QueryFullProcessImageNameW", "ptr", h, "uint", 0, "ptr", buf, "uint*", &len, "int")
            s := StrGet(buf, len, "UTF-16")
        DllCall("CloseHandle", "ptr", h)
        return s
    }

    ; "{known folder GUID}\rest" -> the real path (the taskbar names unpackaged exes that way)
    static _ExpandKnownFolder(id) {
        if !RegExMatch(id, "^(\{[0-9A-Fa-f-]{36}\})\\(.*)$", &m)
            return id
        if DllCall("shell32\SHGetKnownFolderPath", "ptr", Taskbar._Guid(m[1]), "uint", 0, "ptr", 0, "ptr*", &p := 0, "int") != 0
            return id
        s := StrGet(p, "UTF-16")
        DllCall("ole32\CoTaskMemFree", "ptr", p)
        return s "\" m[2]
    }

    static _Guid(s) {
        b := Buffer(16, 0)
        DllCall("ole32\CLSIDFromString", "str", s, "ptr", b)
        return b
    }

    static _PKey(s, pid) {
        b := Buffer(20, 0)
        DllCall("ole32\CLSIDFromString", "str", s, "ptr", b)
        NumPut("uint", pid, b, 16)
        return b
    }

    ; ================================================================ order

    ; The windows `hwnds` (most recently used first) in taskbar order: by button, left to right; the windows
    ; of one combined button in the order given; windows with no button the script can see (taskbar overflow,
    ; an app id nobody could read) after all others, in the order given. appIds: optional Map hwnd -> app id
    ; already known. Returns {order, source: "read" | "unreadable", ms, buttons}. Unreadable (no taskbar, no
    ; UI Automation, no button): the order given, unchanged.
    static Order(hwnds, appIds := "") {
        t0 := Win32.QPC()
        res := {order: hwnds.Clone(), source: "unreadable", ms: 0, buttons: 0}
        buttons := this.Buttons()
        if !IsObject(buttons) {
            res.ms := Round(Win32.QPC() - t0, 1)
            return res
        }
        res.source := "read", res.buttons := buttons.Length
        idOf := Map(), pathOf := Map()
        for h in hwnds
            idOf[h] := IsObject(appIds) && appIds.Has(h) ? appIds[h] : this.AppId(h)
        slot := Map()                                     ; hwnd -> button index
        expanded := Map()
        for i, b in buttons {
            if RegExMatch(b.id, "i)^Window:\s*(0x[0-9a-f]+)", &m) {
                h := Integer(m[1])
                if !slot.Has(h)
                    slot[h] := i
                continue
            }
            id := RegExReplace(b.id, "i)^Appid:\s*")
            for h in hwnds
                if !slot.Has(h) && idOf[h] != "" && idOf[h] = id
                    slot[h] := i
            if InStr(id, "\")
                expanded[i] := this._ExpandKnownFolder(id)
        }
        ; a window with no app id: its button by the exe path behind a known-folder GUID (rule 2)
        for h in hwnds {
            if slot.Has(h) || idOf[h] != ""
                continue
            pid := 0
            DllCall("GetWindowThreadProcessId", "ptr", h, "uint*", &pid)
            path := this.ProcessPath(pid)
            if path = ""
                continue
            for i, p in expanded
                if p = path {
                    slot[h] := i
                    break
                }
        }
        order := []
        for i, b in buttons
            for h in hwnds
                if slot.Has(h) && slot[h] = i
                    order.Push(h)
        for h in hwnds
            if !slot.Has(h)
                order.Push(h)
        res.order := order
        res.ms := Round(Win32.QPC() - t0, 1)
        return res
    }
}
