#Requires AutoHotkey v2.0
#SingleInstance Off
; setup.ahk <t1..t5> -- put the windows opened by test\apps.ahk into a task's start state (CUA eval harness).
#Include %A_ScriptDir%\..\test\lib\winprobe.ahk
task := A_Args[1]
H := Map()
for w in ReadRegistry()
    H[w.kind] := w.hwnd
kinds := (task = "t2") ? ["notepad"] : (task = "t3" || task = "t4") ? ["win32", "notepad"] : ["win32", "regedit", "notepad"]
POS := Map("notepad", [60, 40, 720, 480], "win32", [220, 130, 720, 480], "regedit", [380, 220, 720, 480])
for k in kinds {
    if !H.Has(k) {
        FileAppend("setup: window kind " k " is not open`n", "**")
        ExitApp(3)
    }
    EnsureRestored(H[k])
    p := POS[k]
    MoveFrame(H[k], p[1], p[2], p[3], p[4])
}
; Notepad restores a session tab another project left on the VM (C:\Users\Public\note.txt): show a fresh, empty
; tab instead (Notepad does not restore empty tabs, so nothing piles up between runs)
if H.Has("notepad") {
    WinActivate("ahk_id " H["notepad"])
    WinWaitActive("ahk_id " H["notepad"], , 2)
    if !InStr(WinGetTitle("ahk_id " H["notepad"]), "Untitled") {
        SendEvent("^n")
        Sleep(600)
    }
}
; activation order: the last one in `kinds` is the active (most recent) window
for k in kinds {
    WinActivate("ahk_id " H[k])
    WinWaitActive("ahk_id " H[k], , 2)
    Sleep(250)
}
if task = "t2" {
    WinMaximize("ahk_id " H["notepad"])
    WaitSettled(H["notepad"], 150, 2000)
}
if task = "t3" {
    WinMinimize("ahk_id " H["win32"])
    WaitSettled(H["win32"], 150, 2000)
    WinActivate("ahk_id " H["notepad"])
}
MouseMove(1100, 700, 0)
st := []
for k in kinds
    st.Push(Map("kind", k, "frame", RectStr(FrameOf(H[k])), "minmax", WinGetMinMax(H[k])))
Out(Map("setup", task, "active", WinExist("A") = H[kinds[kinds.Length]] ? kinds[kinds.Length] : Format("0x{:X}", WinExist("A")), "windows", st))
