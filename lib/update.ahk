#Requires AutoHotkey v2.0
; update.ahk -- the Update action: bring this clone of ahk-gordon up to GitHub's main and restart the scripts
; with it. Nothing runs until Dan asks: the key Ctrl+Shift+F24 (scripts\Update.ahk, a row of script-keys.ahk)
; or the tray item "Update from GitHub". Both call AhkUpdate().
;
;   #Include lib\update.ahk                 ; in main.ahk: the FIRST include, right after the UseUiAccess block
;                                           ; (its top-level code arms the restart guard; whatever starts before it is unguarded)
;
; Steps: git fetch origin main (60 s), fast-forward only (local edits to files the update does not touch stay;
; an edit the update would overwrite, or commits of the clone's own, refuse it and change nothing), then
; AutoHotkey's /Validate of main.ahk (30 s), then Reload(). Never stash, never reset --hard.
;
; Restart safety (as the shortcut editor's Apply, scripts\shortcuts\shortcut-editor.ahk section 8): before Reload() the file
; update.last (git-ignored) is written with the old and new commit. The new instance arms a guard at start;
; 3 s later, with no error, it deletes update.last and shows "Updated to <sha>". If the new version does not
; load (the old instance is still alive 3 s after Reload()), or its start throws or exits, the update is undone
; with `git reset --keep <old>` and the old version runs again. If that reset itself fails, a message box says
; so and gives the command to run by hand.
;
; Tests: with the environment variable AHK_UPDATE_LOG set, every outcome is one JSON line in that file before
; any message: {"update":"uptodate"|"updated"|"failed","from":"<sha>","to":"<sha>","reason":"<text>"}.
; test/update-test.sh drives it on the VM.
#Include %A_LineFile%\..\..\scripts\shortcuts\script-keyboard.ahk

AhkUpdater.StartCheck()

; The update action (scripts\Update.ahk and the tray item call this). A press while an update runs is ignored.
AhkUpdate(*) => AhkUpdater.Start()

class AhkUpdater {
    static Title := "AHK update"
    static GitWin := "C:\Program Files\Git\cmd\git.exe"
    static FetchMs := 60000, ValidateMs := 30000, AliveMs := 3000
    static Running := false
    static LogFile := ""

    static _gitExe := "", _old := "", _new := "", _reloadT := 0, _aliveTimer := 0
    static _armed := false, _info := "", _merged := "", _mergedNew := ""

    static Marker => A_ScriptDir "\update.last"

    ; ================================================================ start of every instance

    ; Top-level code of this file: the tray item, and the marker an update left (update.last).
    ;   kind=pending     this instance is the new version: arm the guard, finish 3 s later (_StartOk)
    ;   kind=rolledback  this instance is the old version again after a failed start: say so
    static StartCheck() {
        this.LogFile := EnvGet("AHK_UPDATE_LOG")
        try {
            A_TrayMenu.Insert("1&", "Update from GitHub", (*) => AhkUpdate())
            A_TrayMenu.Insert("2&")
        }
        info := this._ReadMarker()
        if !IsObject(info)
            return
        kind := info.Get("kind", "")
        if kind = "rolledback" {
            try FileDelete(this.Marker)
            text := "The new version does not load (" info.Get("msg", "?") "), so the update was undone. Still on "
                . this._Short(info.Get("old", "?")) "."
            title := this.Title
            SetTimer(() => MsgBox(text, title, "Iconx T60"), -200)
            return
        }
        if kind != "pending"
            return
        age := 999
        try age := DateDiff(A_Now, info["time"], "Seconds")
        if age > 120 {                                   ; left over from a start long ago: not this restart's
            try FileDelete(this.Marker)
            return
        }
        this._armed := true, this._info := info
        OnError(ObjBindMethod(AhkUpdater, "_StartError"))
        OnExit(ObjBindMethod(AhkUpdater, "_StartExit"))
        SetTimer(ObjBindMethod(AhkUpdater, "_StartOk", A_TickCount), -this.AliveMs)
    }

    ; 3 s into the new version's start with no error: the update is done. Waits for the end of the auto-execute
    ; section (ScriptKeysBind, the last line of script-keys.ahk, has run) for at most 30 s.
    static _StartOk(t0) {
        if !this._armed
            return
        if !ScriptKeyboard.Calls && A_TickCount - t0 < 30000 {
            SetTimer(ObjBindMethod(AhkUpdater, "_StartOk", t0), -500)
            return
        }
        this._armed := false
        info := this._info
        try FileDelete(this.Marker)
        this._Log("updated", info.Get("old", ""), info.Get("new", ""), "")
        text := "Updated to " this._Short(info.Get("new", "?"))
        loop 5
            if info.Get("s" A_Index, "") != ""
                text .= "`n" info["s" A_Index]
        try TrayTip(text, this.Title)
    }

    ; An error while the new version starts: put the old commit back and start once more.
    static _StartError(e, mode) {
        if !this._armed
            return 0
        msg := e is Error ? e.Message (e.Extra != "" ? ": " e.Extra : "") : String(e)
        return this._StartFailed(msg)
    }

    ; The new version exits while it starts (ExitApp, or a runtime error in a script that is not persistent).
    static _StartExit(reason, code) {
        if !this._armed || !(reason = "Exit" || reason = "Error")
            return 0
        this._StartFailed("it exited while starting (" reason " " code ")")
        return 0
    }

    static _StartFailed(msg) {
        this._armed := false
        msg := this._OneLine(msg)
        info := this._info, old := info.Get("old", ""), new := info.Get("new", "")
        err := this._ResetKeep(old)
        if err != "" {
            try FileDelete(this.Marker)
            this._Log("failed", old, new, "the new version does not load (" msg "); undo failed: " err)
            MsgBox(this._ResetFailedText(msg, old, err) "`n`nNo AutoHotkey scripts are running now: after that command, start main.ahk again.", this.Title, "Iconx T60")
            return 1
        }
        this._Log("failed", old, new, "the new version does not load (" msg "); undone")
        this._WriteMarker("kind=rolledback`nold=" old "`nnew=" new "`nmsg=" msg)
        args := ""
        for a in A_Args
            args .= ' "' a '"'
        try Run('"' A_AhkPath '" /restart "' A_ScriptFullPath '"' args)
        ExitApp(1)
        return 1
    }

    ; ================================================================ the update

    static Start() {
        if this.Running
            return
        this.Running := true
        reloading := false, this._merged := ""
        try
            reloading := this._Update()
        catch as e {
            if this._merged != "" {                          ; the fast-forward ran: never leave the unvalidated tree
                try FileDelete(this.Marker)
                if this._aliveTimer
                    SetTimer(this._aliveTimer, 0)
                this._Undo(this._merged, this._mergedNew, "internal error: " e.Message)
            } else
                this._Fail("", "", "internal error: " e.Message, "The update stopped with an error (" e.Message "), so nothing changed.")
        }
        if !reloading
            this.Running := false
        ToolTip(, , , 15)
    }

    ; true when Reload() was called (the old instance waits to be replaced)
    static _Update() {
        EnvSet("GIT_TERMINAL_PROMPT", "0")
        EnvSet("GCM_INTERACTIVE", "never")
        this._gitExe := this._GitPath()
        if this._gitExe = ""
            return this._Fail("", "", "no git", "Git for Windows is not installed, so nothing changed.")
        ToolTip("Updating AHK scripts…", , , 15)
        r := this._Git("rev-parse --is-inside-work-tree")
        branch := "none"
        if !r.code && r.out = "true" {
            b := this._Git("symbolic-ref --quiet --short HEAD")
            branch := b.code ? "detached" : b.out
        }
        if branch != "main"
            return this._Fail("", "", "not a clone on main (branch " branch ")"
                , A_ScriptDir " is not a clone of ahk-gordon on main (branch " branch "), so nothing changed.")
        f := this._Git("fetch --quiet origin main", this.FetchMs)
        if f.code
            return this._Fail("", "", "fetch failed: " this._FirstLine(f.out, f.code)
                , "Could not reach GitHub, so nothing changed.`n`n" this._FirstLine(f.out, f.code))
        old := this._Git("rev-parse HEAD").out
        n := this._Git("rev-parse --verify --quiet origin/main")
        if n.code                                        ; a clone without the usual remote-tracking branch
            n := this._Git("rev-parse --verify --quiet FETCH_HEAD")
        new := n.out
        if !RegExMatch(old, "^[0-9a-f]{40}$") || !RegExMatch(new, "^[0-9a-f]{40}$")
            return this._Fail("", "", "no commits to compare", "Could not read the commits of " A_ScriptDir ", so nothing changed.")
        if old = new {
            this._Log("uptodate", old, new, "")
            try TrayTip("Already up to date (" this._Short(old) ").", this.Title)
            return false
        }
        ahead := this._Git("rev-list --count " new "..HEAD")
        if ahead.code || ahead.out != "0"
            return this._Fail(old, new, "own commits", "This clone has commits GitHub's main does not have, so nothing changed.")
        m := this._Git("merge --ff-only --quiet " new)
        if m.code {
            files := ""
            for ln in StrSplit(m.out, "`n", "`r")
                if SubStr(ln, 1, 1) = "`t" && Trim(ln) != ""
                    files .= (files = "" ? "" : ", ") Trim(ln)
            if files != ""
                return this._Fail(old, new, "local changes: " files, "Your local changes to " files " clash with the update, so nothing changed.")
            if InStr(m.out, "fast-forward")
                return this._Fail(old, new, "own commits", "This clone has commits GitHub's main does not have, so nothing changed.")
            return this._Fail(old, new, "merge failed: " this._FirstLine(m.out, m.code)
                , "The update could not be applied, so nothing changed.`n`n" this._FirstLine(m.out, m.code))
        }
        this._merged := old, this._mergedNew := new            ; from here an error undoes the merge (Start)
        v := EnvGet("AHK_UPDATE_VALIDATE") = "0" ? {code: 0, line: ""} : this._Validate()   ; =0: tests only (the alive-timer path)
        if v.code != 0
            return this._Undo(old, new, v.code = -2 ? "the check took more than " this.ValidateMs // 1000 " s" : v.line)
        subjects := StrSplit(this._Git("log -n 5 --format=%s " old ".." new).out, "`n", "`r")
        text := "kind=pending`nold=" old "`nnew=" new "`ntime=" A_Now
        for i, s in subjects
            if i <= 5 && Trim(s) != ""
                text .= "`ns" i "=" this._OneLine(s)
        if !this._WriteMarker(text)
            return this._Undo(old, new, "update.last could not be written")
        this._old := old, this._new := new
        this._reloadT := A_TickCount
        this._aliveTimer := ObjBindMethod(AhkUpdater, "_StillAlive")
        SetTimer(this._aliveTimer, -this.AliveMs)
        ToolTip(, , , 15)
        Reload()
        return true
    }

    ; In the old instance, 3 s after Reload(): still alive, so the new version did not take over. While the
    ; instance Reload() started runs and shows no window it is still loading: wait (every 0.5 s, 30 s in all).
    ; Otherwise it did not load (AutoHotkey's error box is up, or it is gone): close it and undo.
    static _StillAlive() {
        if A_TickCount - this._reloadT < 30000 && this._NewInstanceLoading() {
            SetTimer(this._aliveTimer, -500)
            return
        }
        why := this._CloseNewInstance()
        try FileDelete(this.Marker)
        this._Undo(this._old, this._new, why != "" ? why : "it did not start")
        this.Running := false
    }

    ; git reset --keep <old>, then the failure message. Returns false (nothing restarts).
    static _Undo(old, new, why) {
        why := this._OneLine(why)
        err := this._ResetKeep(old)
        if err != "" {
            this._Log("failed", old, new, "the new version does not load (" why "); undo failed: " err)
            ToolTip(, , , 15)
            this.Running := false
            MsgBox(this._ResetFailedText(why, old, err), this.Title, "Iconx T60")
            return false
        }
        return this._Fail(old, new, "the new version does not load (" why "); undone"
            , "The new version does not load (" why "), so the update was undone. Still on " this._Short(old) ".")
    }

    static _ResetFailedText(why, old, err) => "The new version does not load (" why "), and undoing the update failed: "
        . err "`n`nThe scripts folder now holds the new version, which does not load. Undo it by hand in a command prompt:`n`n"
        . '"' this._gitExe '" -C "' A_ScriptDir '" reset --keep ' old

    ; "" when done, else git's first error line
    static _ResetKeep(old) {
        if !RegExMatch(old, "^[0-9a-f]{40}$")
            return "no old commit to go back to"
        if this._gitExe = ""
            this._gitExe := this._GitPath()
        r := this._Git("reset --quiet --keep " old)
        return r.code ? this._FirstLine(r.out, r.code) : ""
    }

    ; log first, then the message box; returns false
    static _Fail(old, new, reason, text) {
        this._Log("failed", old, new, reason)
        ToolTip(, , , 15)
        this.Running := false
        MsgBox(text, this.Title, "Iconx T60")
        return false
    }

    ; ================================================================ helpers

    static _GitPath() {
        if FileExist(this.GitWin)
            return this.GitWin
        loop parse EnvGet("PATH"), ";" {
            d := Trim(A_LoopField, ' "')
            if d != "" && FileExist(RTrim(d, "\") "\git.exe")
                return RTrim(d, "\") "\git.exe"
        }
        return ""
    }

    ; one git command, hidden, in A_ScriptDir, through cmd with stdout and stderr in a temp file:
    ; {code, out}; code -2 when it took longer than `ms` (its process tree is killed)
    static _Git(args, ms := 30000) {
        out := A_Temp "\ahk-update-" ProcessExist() "-" A_TickCount ".txt"
        r := this._RunHidden('"' this._gitExe '" ' args, out, ms)
        return {code: r.code, out: Trim(r.out, " `t`r`n")}
    }

    static _RunHidden(cmdline, outFile, ms) {
        try FileDelete(outFile)
        cmd := A_ComSpec ' /c "' cmdline ' > "' outFile '" 2>&1"'
        code := -1, pid := 0
        try {
            Run(cmd, A_ScriptDir, "Hide", &pid)
            h := DllCall("OpenProcess", "uint", 0x101000, "int", 0, "uint", pid, "ptr")      ; SYNCHRONIZE | QUERY_LIMITED_INFORMATION
            if h {
                if DllCall("WaitForSingleObject", "ptr", h, "uint", ms, "uint") = 0
                    DllCall("GetExitCodeProcess", "ptr", h, "uint*", &code)
                else {
                    code := -2
                    try RunWait(A_ComSpec ' /c taskkill /T /F /PID ' pid, , "Hide")
                }
                DllCall("CloseHandle", "ptr", h)
            } else
                code := ProcessWaitClose(pid, ms // 1000) ? -2 : -1      ; the exit code is unknown: never a success
        }
        txt := ""
        try txt := FileRead(outFile, "UTF-8")
        try FileDelete(outFile)
        return {code: code, out: txt}
    }

    ; /Validate of main.ahk: {code, line}; code -2 = it took longer than ValidateMs (a failure too). Through a
    ; wrapper that sends load-time warnings to stdout (by default each is a message box, which would hang the
    ; check, and which the restarted script would show): a warning fails the check like an error.
    static _Validate() {
        wrap := A_Temp "\ahk-update-validate-" ProcessExist() ".ahk"
        out := A_Temp "\ahk-update-validate-" ProcessExist() ".txt"
        try FileDelete(wrap)
        try FileAppend("#Warn VarUnset, StdOut`n#Warn Unreachable, StdOut`n#Include " A_ScriptDir "\`n#Include main.ahk`n", wrap, "UTF-8")
        catch as e
            return {code: 1, line: "could not write " wrap " (" e.Message ")"}
        r := this._RunHidden('"' A_AhkPath '" /ErrorStdOut=UTF-8 /Validate "' wrap '"', out, this.ValidateMs)
        try FileDelete(wrap)
        if r.code = 0 && InStr(r.out, "==>")
            r.code := 1
        line := ""
        for ln in StrSplit(r.out, "`n", "`r")
            if InStr(ln, "==>") || line = "" && Trim(ln) != "" {
                line := Trim(ln)
                if InStr(ln, "==>")
                    break
            }
        ; "C:\x\scripts\Foo.ahk (23) : ==> Missing """  ->  "Foo.ahk (23): Missing """"
        if RegExMatch(line, "^(.*?)\s*\((\d+)\)\s*:\s*==>\s*(.*)$", &m) {
            SplitPath(m[1], &fname)
            line := fname " (" m[2] "): " m[3]
        }
        if r.code != 0 && line = ""
            line := "exit code " r.code
        return {code: r.code, line: line}
    }

    ; A child process of this one running AutoHotkey that has no visible window: the new instance, loading.
    ; (The same test as the shortcut editor's _NewInstanceLoading, scripts\shortcuts\shortcut-editor.ahk.)
    static _NewInstanceLoading() {
        dhw := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        loading := false
        for pid in this._Children()
            if ProcessExist(pid) && !WinExist("ahk_pid " pid)
                loading := true
        DetectHiddenWindows(dhw)
        return loading
    }

    ; Close the new instance that did not load; returns the first line of its error box ("" when none)
    static _CloseNewInstance() {
        dhw := A_DetectHiddenWindows
        DetectHiddenWindows(false)
        why := ""
        for pid in this._Children() {
            if why = "" && WinExist("ahk_class #32770 ahk_pid " pid) {
                txt := ""
                try txt := WinGetText()
                for ln in StrSplit(txt, "`n", "`r")
                    if Trim(ln) != "" && !RegExMatch(ln, "^&?(OK|Cancel|Abort|Retry|Ignore|Continue|Try Again|Yes|No)$") {
                        why := Trim(ln)
                        break
                    }
            }
            try ProcessClose(pid)
        }
        DetectHiddenWindows(dhw)
        return why
    }

    static _Children() {
        SplitPath(A_AhkPath, &exe)
        me := ProcessExist()
        kids := []
        snap := DllCall("CreateToolhelp32Snapshot", "uint", 2, "uint", 0, "ptr")        ; TH32CS_SNAPPROCESS
        if snap = -1 || !snap
            return kids
        ; PROCESSENTRY32W: th32ProcessID at 8, th32ParentProcessID and szExeFile after the pointer-sized heap id
        sz := A_PtrSize = 8 ? 568 : 556, offParent := A_PtrSize = 8 ? 32 : 24, offExe := A_PtrSize = 8 ? 44 : 36
        pe := Buffer(sz, 0), NumPut("uint", sz, pe)
        if DllCall("Process32FirstW", "ptr", snap, "ptr", pe)
            loop {
                if NumGet(pe, offParent, "uint") = me && StrGet(pe.Ptr + offExe, 260, "UTF-16") = exe
                    kids.Push(NumGet(pe, 8, "uint"))
            } until !DllCall("Process32NextW", "ptr", snap, "ptr", pe)
        DllCall("CloseHandle", "ptr", snap)
        return kids
    }

    static _ReadMarker() {
        if !FileExist(this.Marker)
            return ""
        info := Map()
        try {
            for ln in StrSplit(FileRead(this.Marker, "UTF-8"), "`n", "`r")
                if (p := InStr(ln, "="))
                    info[SubStr(ln, 1, p - 1)] := SubStr(ln, p + 1)
        }
        return info
    }

    static _WriteMarker(text) {
        try FileDelete(this.Marker)
        try {
            FileAppend(text "`n", this.Marker, "UTF-8-RAW")
            return true
        }
        return false
    }

    static _Log(what, from, to, reason) {
        if this.LogFile = ""
            return
        line := '{"update":"' what '","from":"' from '","to":"' to '","reason":"' _ScriptJson(reason) '"}'
        try FileAppend(line "`n", this.LogFile, "UTF-8-RAW")
    }

    static _Short(sha) => SubStr(sha, 1, 7)
    static _OneLine(s) => Trim(RegExReplace(s, "\s*[\r\n]+\s*", " "))
    static _FirstLine(out, code) {
        if code = -2
            return "git took too long and was stopped"
        for ln in StrSplit(out, "`n", "`r")
            if Trim(ln) != ""
                return Trim(ln)
        return "git exit code " code
    }
}
