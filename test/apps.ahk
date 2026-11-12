#Requires AutoHotkey v2.0
#SingleInstance Off
; apps.ahk -- open and close the standard set of test windows, one per "kind" of window frame.
;
;   test/vm.sh run apps.ahk open                 open the default set (every kind below marked default)
;   test/vm.sh run apps.ahk open edge gui-tool   open only these kinds (adds to what is already open)
;   test/vm.sh run apps.ahk open all             default set plus the optional kinds
;   test/vm.sh run apps.ahk list                 one JSON line per registered window that still exists
;   test/vm.sh run apps.ahk close                close every registered window, stop the helper processes
;   test/vm.sh run apps.ahk kinds                print the kind table
;
; Every opened window is written to C:\ahk-gordon\run\windows.tsv as  kind <TAB> hwnd <TAB> pid.
; Probe scripts find their targets through ReadRegistry() in lib\winprobe.ahk, never by title.
; The AutoHotkey Gui kinds live in one resident helper process (this script with the "guis" argument).
;
; Apps are started through the shell (ShellRun) so that they are not elevated when this script is,
; except kinds marked direct, which need the elevation. On the test VM UAC is off, so everything is
; elevated anyway.
PROBE_DPI_CONTEXT := 0      ; stay a stock system-DPI-aware script: the Gui kinds must look like normal AHK windows
#Include lib\winprobe.ahk

RUN_DIR := "C:\ahk-gordon\run"
VSCODE := "C:\ahk-gordon\apps\vscode\Code.exe"
EDGE := FindEdge()

; kind, default?, launcher (exe, args), class to wait for, exe to wait for, title fragment, direct?
KINDS := [
    {kind: "win32",     def: 1, exe: "fontview.exe", args: A_WinDir "\Fonts\arial.ttf", cls: "FontViewWClass", proc: "fontview.exe", note: "classic resizable Win32 (Font Viewer)"},
    {kind: "regedit",   def: 1, exe: A_WinDir "\regedit.exe", args: "", cls: "RegEdit_RegEdit", proc: "regedit.exe", direct: 1, note: "classic resizable Win32, elevated"},
    {kind: "charmap",   def: 1, exe: "charmap.exe", args: "", cls: "#32770", proc: "charmap.exe", note: "classic dialog, not resizable"},
    {kind: "notepad",   def: 1, exe: "notepad.exe", args: "", cls: "Notepad", proc: "Notepad.exe", note: "Windows 11 Notepad (packaged, XAML title bar)"},
    {kind: "explorer",  def: 1, exe: "explorer.exe", args: "C:\Users\Public", cls: "CabinetWClass", proc: "explorer.exe", note: "File Explorer"},
    {kind: "conhost",   def: 1, exe: "conhost.exe", args: "cmd.exe /k title ahkg-conhost", cls: "ConsoleWindowClass", proc: "", note: "classic console host"},
    {kind: "terminal",  def: 1, exe: "wt.exe", args: "-w new", cls: "CASCADIA_HOSTING_WINDOW_CLASS", proc: "WindowsTerminal.exe", note: "Windows Terminal"},
    {kind: "edge",      def: 1, exe: EDGE, args: '--user-data-dir="' RUN_DIR '\edge-profile" --no-first-run --no-default-browser-check --disable-background-mode --new-window about:blank', cls: "Chrome_WidgetWin_1", proc: "msedge.exe", note: "Chromium browser"},
    {kind: "vscode",    def: 1, exe: VSCODE, args: '--new-window --disable-updates --skip-welcome --skip-release-notes --disable-workspace-trust --user-data-dir "' RUN_DIR '\code-data" --extensions-dir "' RUN_DIR '\code-ext"', cls: "Chrome_WidgetWin_1", proc: "Code.exe", note: "Electron (VS Code portable zip)"},
    {kind: "calc",      def: 1, exe: "calc.exe", args: "", cls: "ApplicationFrameWindow", proc: "ApplicationFrameHost.exe", title: "Calculator", note: "UWP app in ApplicationFrameHost"},
    {kind: "settings",  def: 0, exe: "ms-settings:", args: "", cls: "ApplicationFrameWindow", proc: "ApplicationFrameHost.exe", title: "Settings", note: "UWP Settings"},
    {kind: "paint",     def: 0, exe: "mspaint.exe", args: "", cls: "MSPaintApp", proc: "mspaint.exe", note: "Windows 11 Paint (packaged)"},
    {kind: "taskmgr",   def: 0, exe: "taskmgr.exe", args: "", cls: "TaskManagerWindow", proc: "Taskmgr.exe", direct: 1, note: "Task Manager (XAML, large minimum size)"},
]
; AutoHotkey Gui kinds: kind, default?, Gui options, DPI context for the creating thread (0 = stock)
GUIS := [
    {kind: "gui-resize",           def: 1, opt: "+Resize", color: "2E7D32"},
    {kind: "gui-fixed",            def: 1, opt: "", color: "1565C0"},
    {kind: "gui-tool",             def: 1, opt: "+ToolWindow", color: "EF6C00"},
    {kind: "gui-tool-resize",      def: 1, opt: "+ToolWindow +Resize", color: "F9A825"},
    {kind: "gui-borderless",       def: 1, opt: "-Caption", color: "6A1B9A"},
    {kind: "gui-nocaption-resize", def: 1, opt: "-Caption +Resize", color: "00838F"},
    {kind: "gui-nocaption-border", def: 1, opt: "-Caption +Border", color: "4E342E"},
    {kind: "gui-minmax",           def: 1, opt: "+Resize +MinSize400x300 +MaxSize900x600", color: "C62828"},
    {kind: "gui-ontop",            def: 0, opt: "+Resize +AlwaysOnTop", color: "37474F"},
    {kind: "gui-pmv2",             def: 1, opt: "+Resize", color: "558B2F", ctx: -4},
    {kind: "gui-unaware",          def: 1, opt: "+Resize", color: "AD1457", ctx: -1},
    {kind: "ahk-main",             def: 1, opt: "main", color: ""},
]

mode := A_Args.Length ? A_Args[1] : "help"
want := []
loop A_Args.Length - 1
    want.Push(A_Args[A_Index + 1])

switch mode {
    case "open":  DoOpen(want)
    case "close": DoClose()
    case "list":  DoList()
    case "kinds": DoKinds()
    case "guis":  DoGuis(want)
    default:
        Say("usage: apps.ahk open [kind...|all] | close | list | kinds")
        ExitApp(2)
}
if mode != "guis"
    ExitApp(0)

; ---------------------------------------------------------------- open

Wanted(k, want) {
    if !want.Length
        return k.def
    for w in want
        if w = "all" || w = k.kind
            return true
    return false
}

DoOpen(want) {
    DirCreate(RUN_DIR)
    have := Map()
    for e in ReadRegistry()
        have[e.kind] := e.hwnd
    for k in KINDS {
        if !Wanted(k, want) || have.Has(k.kind)
            continue
        if InStr(k.exe, "\") && !FileExist(k.exe) {
            Out({kind: k.kind, opened: 0, why: "not installed: " k.exe})
            continue
        }
        before := Map()
        for h in WinGetList()
            before[h] := 1
        t0 := A_TickCount
        try {
            if k.HasOwnProp("direct")
                Run('"' k.exe '" ' k.args)
            else
                ShellRun(k.exe, k.args)
        } catch as e {
            Out({kind: k.kind, opened: 0, why: "launch failed: " e.Message})
            continue
        }
        hwnd := WaitNewWindow(before, k, 20000)
        if !hwnd {
            Out({kind: k.kind, opened: 0, why: "no window after 20 s"})
            continue
        }
        Register(k.kind, hwnd)
        Out({kind: k.kind, opened: 1, hwnd: Format("0x{:X}", hwnd), ms: A_TickCount - t0, class: WinGetClass(hwnd), exe: SafeGet(() => WinGetProcessName(hwnd))})
    }
    ; Gui kinds: one resident helper creates whatever is missing.
    need := ""
    for g in GUIS
        if Wanted(g, want) && !have.Has(g.kind)
            need .= " " g.kind
    if need != "" {
        try FileDelete(RUN_DIR "\guis.ready")
        Run('"' A_AhkPath '" "' A_ScriptFullPath '" guis' need)
        t0 := A_TickCount
        while !FileExist(RUN_DIR "\guis.ready") && A_TickCount - t0 < 10000
            Sleep(50)
        for e in ReadRegistry()
            if InStr(need, " " e.kind) && (InStr(e.kind, "gui-") = 1 || e.kind = "ahk-main")
                Out({kind: e.kind, opened: 1, hwnd: Format("0x{:X}", e.hwnd)})
    }
}

Register(kind, hwnd) {
    FileAppend(kind "`t" hwnd "`t" SafeGet(() => WinGetPID(hwnd), 0) "`n", RegistryPath(), "UTF-8-RAW")
}

; A new, visible, unowned, uncloaked top-level window of the expected class (and exe / title when given).
WaitNewWindow(before, k, timeout) {
    t0 := A_TickCount
    while A_TickCount - t0 < timeout {
        for hwnd in WinGetList() {
            if before.Has(hwnd)
                continue
            try {
                if WinGetClass(hwnd) != k.cls
                    continue
                if k.proc != "" && WinGetProcessName(hwnd) != k.proc
                    continue
                if k.HasOwnProp("title") && !InStr(WinGetTitle(hwnd), k.title)
                    continue
                if DllCall("GetWindow", "ptr", hwnd, "uint", 4, "ptr")      ; GW_OWNER
                    continue
                if DwmGetInt(hwnd, 14) != 0                                  ; cloaked
                    continue
                r := RectOf(hwnd)
                if !r || r.w < 100 || r.h < 60
                    continue
                Sleep(700)      ; let the app finish its first layout before anyone measures it
                if WinExist("ahk_id " hwnd)
                    return hwnd
            }
        }
        Sleep(100)
    }
    return 0
}

; Launch through Explorer so the app is not elevated (AutoHotkey documentation, "Run": ShellRun).
ShellRun(prms*) {
    try {
        shellWindows := ComObject("Shell.Application").Windows
        desktop := shellWindows.Item(ComValue(19, 8))      ; VT_UI4, SWC_DESKTOP
        tlb := ComObjQuery(desktop, "{4C96BE40-915C-11CF-99D3-00AA004AE837}", "{000214E2-0000-0000-C000-000000000046}")
        ComCall(15, tlb, "ptr*", sv := ComValue(13, 0))
        NumPut("int64", 0x20400, "int64", 0x46000000000000C0, iid := Buffer(16))
        ComCall(15, sv, "uint", 0, "ptr", iid, "ptr*", sfvd := ComValue(9, 0))
        sfvd.Application.ShellExecute(prms*)
    } catch {
        Run('"' prms[1] '" ' (prms.Length > 1 ? prms[2] : ""))
    }
}

FindEdge() {
    for p in [EnvGet("ProgramFiles(x86)") "\Microsoft\Edge\Application\msedge.exe", EnvGet("ProgramFiles") "\Microsoft\Edge\Application\msedge.exe"]
        if FileExist(p)
            return p
    return "msedge.exe"
}

; ---------------------------------------------------------------- the resident Gui host

DoGuis(want) {
    global HostGuis := []
    Persistent(true)
    FileAppend(ProcessExist() "`n", RUN_DIR "\guis.pid")
    n := 0
    for g in GUIS {
        hit := false
        for w in want
            if w = g.kind
                hit := true
        if !hit
            continue
        n++
        if g.opt = "main" {
            hwnd := A_ScriptHwnd
            WinSetTitle("ahk-main", hwnd)
            DetectHiddenWindows(true)
            WinMove(60 + 30 * n, 40 + 30 * n, 520, 360, hwnd)
            WinShow(hwnd)
            DetectHiddenWindows(false)
            Register(g.kind, hwnd)
            continue
        }
        old := 0
        if g.HasOwnProp("ctx")
            old := DllCall("SetThreadDpiAwarenessContext", "ptr", g.ctx, "ptr")
        win := Gui(g.opt, g.kind)
        win.BackColor := g.color
        win.SetFont("s11 cWhite", "Segoe UI")
        win.AddText("x10 y10", g.kind "`n" (g.opt = "" ? "(default options)" : g.opt))
        win.Show("x" (60 + 30 * n) " y" (40 + 30 * n) " w420 h260 NoActivate")
        if old
            DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
        HostGuis.Push(win)
        Register(g.kind, win.Hwnd)
    }
    FileAppend("ready`n", RUN_DIR "\guis.ready")
}

; ---------------------------------------------------------------- close / list

DoClose() {
    reg := ReadRegistry()
    for e in reg {
        try {
            if InStr(e.kind, "gui-") = 1 || e.kind = "ahk-main"
                continue
            WinClose(e.hwnd)
        }
    }
    ; the Gui host processes
    if FileExist(RUN_DIR "\guis.pid") {
        for pid in StrSplit(FileRead(RUN_DIR "\guis.pid"), "`n", "`r")
            if pid != "" && ProcessExist(pid)
                ProcessClose(pid)
        FileDelete(RUN_DIR "\guis.pid")
    }
    t0 := A_TickCount, left := reg.Length
    while left && A_TickCount - t0 < 6000 {
        left := 0
        for e in reg
            if WinExist("ahk_id " e.hwnd)
                left++
        Sleep(100)
    }
    ; stragglers: kill by pid, but never the shell or the UWP frame host
    for e in reg {
        if WinExist("ahk_id " e.hwnd) {
            name := SafeGet(() => WinGetProcessName(e.hwnd))
            if name = "ApplicationFrameHost.exe" || name = "explorer.exe" {
                try WinKill(e.hwnd)
            } else {
                try ProcessClose(WinGetPID(e.hwnd))
            }
            Out({kind: e.kind, closed: "forced", exe: name})
        }
    }
    ; helper processes of our private Edge profile and the portable VS Code
    killed := 0
    for p in ComObjGet("winmgmts:").ExecQuery("SELECT ProcessId, Name, CommandLine FROM Win32_Process WHERE Name='msedge.exe' OR Name='Code.exe'") {
        cl := ""
        try cl := p.CommandLine
        if InStr(cl, "ahk-gordon") {
            try ProcessClose(p.ProcessId), killed++
        }
    }
    try FileDelete(RegistryPath())
    try FileDelete(RUN_DIR "\guis.ready")
    Out({closed: reg.Length, helperProcessesKilled: killed})
}

DoList() {
    for e in ReadRegistry() {
        f := WinFacts(e.hwnd)
        Out({kind: e.kind, hwnd: Format("0x{:X}", e.hwnd), class: f.class, exe: f.exe, title: SubStr(f.title, 1, 40)
            , style: f.style, exstyle: f.exstyle, flags: StyleFlags(e.hwnd), rect: RectStr(f.rect), frame: RectStr(f.frame)
            , insets: InsStr(f.insets), dpi: f.dpi, aw: f.awareness})
    }
}

DoKinds() {
    for k in KINDS
        Out({kind: k.kind, default: k.def, launches: k.exe " " k.args, class: k.cls, note: k.note})
    for g in GUIS
        Out({kind: g.kind, default: g.def, guiOptions: g.opt, dpiContext: g.HasOwnProp("ctx") ? g.ctx : "stock"})
}
