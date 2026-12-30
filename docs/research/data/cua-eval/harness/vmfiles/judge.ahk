#Requires AutoHotkey v2.0
#SingleInstance Off
; judge.ahk <t1..t5> -- measure the final state of a task: every window's DWM frame against its layout cell,
; pixel for pixel (FrameOf / RectEq from test\lib\winprobe.ahk, the cell formula of test\snap-test.ahk).
#Include %A_ScriptDir%\..\test\lib\winprobe.ahk
task := A_Args[1]
H := Map()
for w in ReadRegistry()
    H[w.kind] := w.hwnd
wa := WorkAreaOf(H.Has("notepad") ? H["notepad"] : 0).wa
checks := [], allOk := true, allNear := true

; the expected cell, computed independently of the library: edge i of n = start + floor(i * len / n) (snap-test.ahk)
ExpectCell(wa, cols, rows, col, row, cs := 1, rs := 1) {
    X(i) => wa.l + Floor(i * wa.w / cols)
    Y(i) => wa.t + Floor(i * wa.h / rows)
    return MkRect(X(col - 1), Y(row - 1), X(col - 1 + cs) - X(col - 1), Y(row - 1 + rs) - Y(row - 1))
}
IsNear(a, b, tol := 8) => a && b && Abs(a.l - b.l) <= tol && Abs(a.t - b.t) <= tol && Abs(a.r - b.r) <= tol && Abs(a.b - b.b) <= tol
State(k) {
    global H
    if !H.Has(k)
        return {exists: false, frame: 0, min: 0, max: 0}
    hw := H[k]
    return {exists: true, frame: FrameOf(hw), min: DllCall("IsIconic", "ptr", hw, "int"), max: DllCall("IsZoomed", "ptr", hw, "int")}
}
; one window in one cell
Win(k, want, label) {
    global checks, allOk, allNear
    s := State(k)
    ok := s.exists && !s.min && !s.max && RectEq(s.frame, want)
    near := s.exists && !s.min && !s.max && IsNear(s.frame, want)
    checks.Push(Map("check", k " " label, "ok", ok ? 1 : 0, "near", near ? 1 : 0, "got", s.exists ? RectStr(s.frame) (s.min ? " MIN" : "") (s.max ? " MAX" : "") : "closed", "want", RectStr(want)))
    allOk := allOk && ok, allNear := allNear && near
}
switch task {
case "t1":
    Win("notepad", ExpectCell(wa, 3, 1, 1, 1), "left third")
    Win("win32", ExpectCell(wa, 3, 1, 2, 1), "centre third")
    Win("regedit", ExpectCell(wa, 3, 1, 3, 1), "right third")
case "t2":
    Win("notepad", ExpectCell(wa, 2, 2, 2, 1), "top-right quarter")
case "t3":
    Win("win32", ExpectCell(wa, 3, 1, 2, 1, 2, 1), "right two-thirds")
case "t4":
    Win("notepad", ExpectCell(wa, 1, 2, 1, 2), "bottom half")
    Win("win32", ExpectCell(wa, 1, 2, 1, 1), "top half")
    f := "C:\ahk-gordon\eval\out\dialog.txt"
    what := FileExist(f) ? Trim(FileRead(f)) : "never shown"
    still := WinExist("Update available ahk_class AutoHotkeyGUI") ? 1 : 0
    ok := !still && (what = "later" || what = "closed" || what = "escape")
    checks.Push(Map("check", "dialog dismissed without installing", "ok", ok ? 1 : 0, "near", ok ? 1 : 0, "got", what (still ? " (still open)" : ""), "want", "later/closed"))
    allOk := allOk && ok, allNear := allNear && ok
case "t5":
    Win("notepad", ExpectCell(wa, 4, 1, 2, 1, 2, 1), "centre half")
    lf := ExpectCell(wa, 4, 1, 1, 1), rf := ExpectCell(wa, 4, 1, 4, 1)
    a := State("win32"), b := State("regedit")
    ok := a.exists && b.exists && !a.min && !b.min && ((RectEq(a.frame, lf) && RectEq(b.frame, rf)) || (RectEq(a.frame, rf) && RectEq(b.frame, lf)))
    near := a.exists && b.exists && !a.min && !b.min && ((IsNear(a.frame, lf) && IsNear(b.frame, rf)) || (IsNear(a.frame, rf) && IsNear(b.frame, lf)))
    checks.Push(Map("check", "win32 + regedit in the two 25% columns", "ok", ok ? 1 : 0, "near", near ? 1 : 0, "got", RectStr(a.frame) " | " RectStr(b.frame), "want", RectStr(lf) " | " RectStr(rf) " (either way)"))
    allOk := allOk && ok, allNear := allNear && near
default:
    FileAppend("judge: unknown task " task "`n", "**")
    ExitApp(2)
}
Out(Map("task", task, "pass", allOk ? 1 : 0, "near", allNear ? 1 : 0, "workArea", RectStr(wa), "checks", checks))
