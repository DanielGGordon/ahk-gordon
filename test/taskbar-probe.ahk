#Requires AutoHotkey v2.0
#SingleInstance Off
; taskbar-probe.ahk -- design-stage probe for docs/layouts-save-design.md: read the Windows 11 taskbar's
; buttons left to right through UI Automation (COM only, no library) and say which windows each stands for.
;
;   test/vm.sh run taskbar-probe.ahk              buttons, windows, the mapping and the timings, JSON lines
;   test/vm.sh run taskbar-probe.ahk tree         every UIA element under Shell_TrayWnd (class, id, name, rect)
;   test/vm.sh run taskbar-probe.ahk time 20      20 timed reads in one process (object creation apart)
;
; A window's button is found by, in this order (`how` in the output): `resolver` (the shell's own
; IApplicationResolver, undocumented), `window-aumid` (the window's own AppUserModelID), `process-aumid` (a
; packaged app's), `path` (the button's id is the exe path behind a known-folder GUID), `exe-name`.
; With "never combine" the buttons' ids are `Window: 0x<hwnd>` and need no mapping (the probe prints them).
;
; Not the library: scripts\windows\taskbar.ahk is written from the design. What this printed on the VM is in the
; design's section 12.
#Include lib\winprobe.ahk

mode := A_Args.Length ? A_Args[1] : "map"

class Uia {
    static obj := 0
    static Get() {
        if !Uia.obj
            Uia.obj := ComObject("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")   ; CUIAutomation, IUIAutomation
        return Uia.obj
    }

    ; every descendant of `hwnd` (or only those whose ClassName is cls), with name, automation id, class and
    ; rectangle read in the one cross-process call (a cache request)
    static Descendants(hwnd, cls := "") {
        u := Uia.Get()
        ComCall(6, u, "ptr", hwnd, "ptr*", &root := 0)                    ; ElementFromHandle
        if !root
            return []
        ComCall(20, u, "ptr*", &req := 0)                                 ; CreateCacheRequest
        for p in [30005, 30011, 30012, 30001, 30003]                      ; Name, AutomationId, ClassName, BoundingRectangle, ControlType
            ComCall(3, req, "int", p)                                     ; AddProperty
        if cls = ""
            ComCall(21, u, "ptr*", &cond := 0)                            ; CreateTrueCondition
        else {
            v := Buffer(24, 0)
            NumPut("ushort", 8, v)                                        ; VT_BSTR
            NumPut("ptr", bstr := DllCall("oleaut32\SysAllocString", "str", cls, "ptr"), v, 8)
            ComCall(23, u, "int", 30012, "ptr", v, "ptr*", &cond := 0)    ; CreatePropertyCondition(ClassName)
            DllCall("oleaut32\SysFreeString", "ptr", bstr)
        }
        ComCall(8, root, "int", 4, "ptr", cond, "ptr", req, "ptr*", &arr := 0)   ; FindAllBuildCache(TreeScope_Descendants)
        out := []
        if arr {
            ComCall(3, arr, "int*", &n := 0)                              ; Length
            loop n {
                ComCall(4, arr, "int", A_Index - 1, "ptr*", &el := 0)     ; GetElement
                rc := Buffer(16, 0)
                ComCall(75, el, "ptr", rc)                                ; CachedBoundingRectangle
                ComCall(53, el, "int*", &ct := 0)                         ; CachedControlType
                out.Push({name: Uia.Str(el, 55), id: Uia.Str(el, 61), cls: Uia.Str(el, 62), type: ct
                    , l: NumGet(rc, 0, "int"), t: NumGet(rc, 4, "int"), r: NumGet(rc, 8, "int"), b: NumGet(rc, 12, "int")})
                ObjRelease(el)
            }
            ObjRelease(arr)
        }
        ObjRelease(cond), ObjRelease(req), ObjRelease(root)
        return out
    }

    static Str(el, index) {
        ComCall(index, el, "ptr*", &b := 0)
        if !b
            return ""
        s := StrGet(b, "UTF-16")
        DllCall("oleaut32\SysFreeString", "ptr", b)
        return s
    }
}

; The shell's own answer to "which taskbar button does this window belong to": IApplicationResolver, the
; undocumented interface the taskbar itself asks (CLSID_StartMenuCacheAndAppResolver). GetAppIDForWindow is
; slot 5 of the Windows 8+ interface. "" when the object or the interface is not there.
class Resolver {
    static obj := 0, tried := false, err := ""
    static AppId(hwnd) {
        if !Resolver.tried {
            Resolver.tried := true
            try
                Resolver.obj := ComObject("{660B90C8-73A9-4B58-8CAE-355B7F55341B}", "{DE25675A-72DE-44B4-9373-05170450C140}")
            catch as e
                Resolver.err := e.Message
        }
        if !Resolver.obj
            return ""
        s := ""
        try {
            if ComCall(5, Resolver.obj, "ptr", hwnd, "ptr*", &p := 0, "int*", &noPin := 0, "int*", &explicit := 0, "int*", &embedded := 0, "int") = 0 && p {
                s := StrGet(p, "UTF-16")
                DllCall("ole32\CoTaskMemFree", "ptr", p)
            }
        } catch as e
            Resolver.err := e.Message
        return s
    }
}

; the AppUserModelID a window carries itself (PKEY_AppUserModel_ID in its property store), or ""
WindowAumid(hwnd) {
    static IID_IPropertyStore := GuidBuf("{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}")
    static PKEY := PKeyBuf("{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}", 5)
    if DllCall("shell32\SHGetPropertyStoreForWindow", "ptr", hwnd, "ptr", IID_IPropertyStore, "ptr*", &ps := 0, "int") != 0 || !ps
        return ""
    pv := Buffer(24, 0), s := ""
    if ComCall(5, ps, "ptr", PKEY, "ptr", pv, "int") = 0 {               ; IPropertyStore::GetValue
        if NumGet(pv, 0, "ushort") = 31                                   ; VT_LPWSTR
            s := StrGet(NumGet(pv, 8, "ptr"), "UTF-16")
        DllCall("ole32\PropVariantClear", "ptr", pv)
    }
    ObjRelease(ps)
    return s
}

; the AppUserModelID of a packaged app's process, or ""
ProcessAumid(pid) {
    h := DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr")      ; PROCESS_QUERY_LIMITED_INFORMATION
    if !h
        return ""
    len := 512, buf := Buffer(1024, 0), s := ""
    if DllCall("GetApplicationUserModelId", "ptr", h, "uint*", &len, "ptr", buf, "int") = 0
        s := StrGet(buf, "UTF-16")
    DllCall("CloseHandle", "ptr", h)
    return s
}

ProcessPath(pid) {
    h := DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr")
    if !h
        return ""
    len := 1024, buf := Buffer(2048, 0), s := ""
    if DllCall("QueryFullProcessImageNameW", "ptr", h, "uint", 0, "ptr", buf, "uint*", &len, "int")
        s := StrGet(buf, len, "UTF-16")
    DllCall("CloseHandle", "ptr", h)
    return s
}

GuidBuf(s) {
    b := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "str", s, "ptr", b)
    return b
}

PKeyBuf(s, pid) {
    b := Buffer(20, 0)
    DllCall("ole32\CLSIDFromString", "str", s, "ptr", b)
    NumPut("uint", pid, b, 16)
    return b
}

; "{known folder GUID}\rest" -> the real path (the taskbar writes unpackaged exes that way)
ExpandKnownFolder(id) {
    if !RegExMatch(id, "^(\{[0-9A-Fa-f-]{36}\})\\(.*)$", &m)
        return id
    if DllCall("shell32\SHGetKnownFolderPath", "ptr", GuidBuf(m[1]), "uint", 0, "ptr", 0, "ptr*", &p := 0, "int") != 0
        return id
    s := StrGet(p, "UTF-16")
    DllCall("ole32\CoTaskMemFree", "ptr", p)
    return s "\" m[2]
}

; what Alt+Tab shows, minimized windows included, top of the stacking first
AltTabWindows() {
    out := []
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        if Ordinary(h)
            out.Push(h)
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    return out
}

Ordinary(h) {
    static shell := Map("Progman", 1, "WorkerW", 1, "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1)
    style := DllCall("GetWindowLongPtrW", "ptr", h, "int", -16, "ptr"), ex := DllCall("GetWindowLongPtrW", "ptr", h, "int", -20, "ptr")
    if !(style & 0x10000000) || (style & 0x40000000) || (ex & 0x08000000) || shell.Has(WinGetClass(h))
        return false
    cloaked := 0
    if DllCall("dwmapi\DwmGetWindowAttribute", "ptr", h, "uint", 14, "int*", &cloaked, "uint", 4, "int") = 0 && cloaked
        return false
    if !(ex & 0x40000) && ((ex & 0x80) || DllCall("GetWindow", "ptr", h, "uint", 4, "ptr"))
        return false
    return true
}

Tray() => DllCall("FindWindowW", "str", "Shell_TrayWnd", "ptr", 0, "ptr")

if mode = "tree" {
    for e in Uia.Descendants(Tray())
        Out(e)
    ExitApp(0)
}

if mode = "time" {
    n := A_Args.Length > 1 ? Integer(A_Args[2]) : 20
    t := QPC()
    Uia.Get()
    tCreate := QPC() - t
    times := []
    loop n {
        t := QPC()
        b := Uia.Descendants(Tray(), "Taskbar.TaskListButtonAutomationPeer")
        times.Push(Round(QPC() - t, 1))
        if A_Index = 1
            count := b.Length
        Sleep(120)
    }
    tAll := []
    loop 5 {
        t := QPC()
        Uia.Descendants(Tray())
        tAll.Push(Round(QPC() - t, 1))
    }
    t := QPC()
    wins := AltTabWindows()
    for h in wins
        WindowAumid(h), ProcessAumid(WinGetPID(h))
    tWin := QPC() - t
    Out({createMs: Round(tCreate, 1), buttons: count, filteredMs: times, wholeTreeMs: tAll, windows: wins.Length, aumidsMs: Round(tWin, 1)})
    ExitApp(0)
}

; ---- map: buttons left to right, windows, and which windows each button stands for
t0 := QPC()
buttons := Uia.Descendants(Tray(), "Taskbar.TaskListButtonAutomationPeer")
tButtons := QPC() - t0
t0 := QPC()
wins := []
for h in AltTabWindows() {
    pid := WinGetPID(h)
    wins.Push({hwnd: h, z: A_Index, exe: SafeGet(() => WinGetProcessName(h)), path: ProcessPath(pid), title: WinGetTitle(h), cls: WinGetClass(h)
        , min: DllCall("IsIconic", "ptr", h, "int"), raumid: "", waumid: WindowAumid(h), paumid: ProcessAumid(pid), button: 0, how: ""})
}
tWins := QPC() - t0
t0 := QPC()
for w in wins
    w.raumid := Resolver.AppId(w.hwnd)
tResolver := QPC() - t0
t0 := QPC()
for w in wins
    Resolver.AppId(w.hwnd)
tResolver2 := QPC() - t0
; left to right (the order UIA returns is checked against x)
sorted := true
for i, b in buttons {
    if i > 1 && b.l < buttons[i - 1].l
        sorted := false
    id := RegExReplace(b.id, "^Appid: ")
    b.appid := id, b.path := ExpandKnownFolder(id), b.windows := []
}
; rule 1: the window's own AppUserModelID; rule 2: its process's (packaged apps); rule 3: the button's id is
; the exe path; rule 4: the id's file name is the exe name
for w in wins {
    for i, b in buttons {
        how := w.raumid != "" && w.raumid = b.appid ? "resolver" : w.waumid != "" && w.waumid = b.appid ? "window-aumid" : w.paumid != "" && w.paumid = b.appid ? "process-aumid"
            : w.path != "" && w.path = b.path ? "path" : ""
        if how != "" {
            w.button := i, w.how := how
            break
        }
    }
    if !w.button
        for i, b in buttons
            if InStr(b.appid, "\") && RegExReplace(b.appid, "^.*\\") = w.exe {
                w.button := i, w.how := "exe-name"
                break
            }
}
for w in wins
    if w.button
        buttons[w.button].windows.Push(Format("0x{:X}", w.hwnd))
for i, b in buttons
    Out({button: i, name: b.name, id: b.id, path: b.path, l: b.l, t: b.t, r: b.r, b: b.b, windows: b.windows})
for w in wins
    Out({hwnd: Format("0x{:X}", w.hwnd), z: w.z, exe: w.exe, cls: w.cls, title: w.title, min: w.min, raumid: w.raumid, waumid: w.waumid, paumid: w.paumid
        , path: w.path, button: w.button, how: w.how})
Out({summary: 1, buttons: buttons.Length, uiaOrderIsLeftToRight: sorted, windows: wins.Length, buttonsMs: Round(tButtons, 1), windowsMs: Round(tWins, 1)
    , resolverFirstMs: Round(tResolver, 1), resolverAgainMs: Round(tResolver2, 1), resolverErr: Resolver.err})
ExitApp(0)
