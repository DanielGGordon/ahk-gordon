#Requires AutoHotkey v2.0
; hotkeys.ahk -- every key binding and setting of this repo, one section per feature. Edit here, or with the
; shortcut editor (last section). The comments describe the keys as shipped; the editor changes the quoted keys
; only. A key with its own modifiers ("^!q" = Ctrl+Alt+Q, "$F13" = F13 alone) ignores SnapModifier.

; ---- window snapping --------------------------------------------------------
Snap.SquareCorners := true      ; square corners while snapped, like Windows' own snap (restored on un-snap)
Snap.BorderColor := ""          ; "" = leave the border alone; e.g. 0x757575 = the opaque seam Windows' snap draws
Snap.Animate := false           ; no restore animation when snapping a maximized or minimized window
Snap.ForceSize := false         ; true = squeeze windows below their own minimum size (their content may break)
Snap.Notify := "problems"       ; tooltip when a snap is refused, a window keeps its own minimum size or ends inexact; "off"

SnapModifier := "^#!"                 ; held with every key below. The shortcut editor changes it, or change this line.
SnapKeys := [
    ; key       action                        ; where the key sits is where the window goes
    ["Left",    SnapLeftHalf],
    ["Right",   SnapRightHalf],
    ["Up",      SnapTopHalf],
    ["Down",    SnapBottomHalf],
    ["u",       SnapTopLeftQuarter],          ; U I
    ["i",       SnapTopRightQuarter],         ; J K
    ["j",       SnapBottomLeftQuarter],
    ["k",       SnapBottomRightQuarter],
    ["d",       SnapLeftThird],               ; D F G = left, centre, right column
    ["f",       SnapCenterThird],
    ["g",       SnapRightThird],
    ["e",       SnapLeftTwoThirds],           ; E above D-F, T above F-G
    ["t",       SnapRightTwoThirds],
    ["c",       SnapLeftFourth],              ; C V B, the row under D F G: 25% | 50% | 25%
    ["v",       SnapCenterHalf],
    ["b",       SnapRightFourth],
    ["y",       SnapTopThird],                ; Y H N run down the keyboard = top, middle, bottom row
    ["h",       SnapMiddleThird],
    ["n",       SnapBottomThird],
    ["o",       SnapTopTwoThirds],            ; O above L
    ["l",       SnapBottomTwoThirds],
    ["7",       SnapTopLeftSixth],            ; 7 8 9 = top row of the 3 x 2 grid
    ["8",       SnapTopCenterSixth],
    ["9",       SnapTopRightSixth],
    ["m",       SnapBottomLeftSixth],         ; M , . = bottom row
    [",",       SnapBottomCenterSixth],
    [".",       SnapBottomRightSixth],
    ["Enter",   SnapFull],
]
SnapBindHotkeys(SnapModifier, SnapKeys)

; ---- layouts: several windows at once -------------------------------------
; One key fills the whole screen with the last few windows you used, the most recent in the first place
; (docs/design.md section 19). Press the same key again to move every window on by one place.
SnapSplit.AnyMonitor := true          ; recent windows on any monitor count; false = only the active window's monitor
SnapSplitKeys := [
    ; key       action                        ; the digit is the number of windows (5: the 50% in the middle)
    ["1",       SnapSplitTopBottom],          ; top half, bottom half
    ["2",       SnapSplitLeftRight],          ; left half, right half
    ["3",       SnapSplitThreeColumns],       ; three equal columns
    ["4",       SnapSplitFourWay],            ; 2 x 2 (left to right, then top to bottom)
    ["5",       SnapSplitWideCenter],         ; 25% | 50% | 25%: the most recent window in the middle
    ["6",       SnapSplitSixWay],             ; 3 x 2
]
SnapSplitBind(SnapModifier, SnapSplitKeys)

; ---- layout picker ------------------------------------------------------------
; A panel of thumbnails: click where the active window should go (docs/picker-design.md).
SnapPicker.Theme := "auto"            ; "auto" follows Windows' app theme; "light" or "dark" forces one
SnapPickerKey := "Space"              ; with SnapModifier: opens the picker
SnapPickerBind(SnapModifier, SnapPickerKey, SnapKeys)

; ---- saved arrangements ----------------------------------------------------
; Save where every window is (three slots) and bring them all back (docs/layouts-save-design.md).
; Reopen missing active web pages in Chrome and Firefox. Set false for position-only arrangements.
SnapSave.BrowserUrls := true
SnapSave.File := A_ScriptDir "\saved-arrangements.ini"    ; the three slots, as text you can read
SnapSaveKeys := [
    ; key       action      slot
    ["F1",      "restore",  1],               ; F1 F2 F3 bring back
    ["F2",      "restore",  2],
    ["F3",      "restore",  3],
    ["F5",      "save",     1],               ; F5 F6 F7 save: one key gap away from F1 F2 F3
    ["F6",      "save",     2],
    ["F7",      "save",     3],
]
SnapSaveBind(SnapModifier, SnapSaveKeys)

; ---- clipboard history ------------------------------------------------------
ClipboardHistory.Limit := 500         ; pins count toward this limit, but are never evicted
ClipboardHistory.RecentHours := 12    ; default view, older retained clips are available in All time
ClipboardHistory.MaxBytes := 4 * 1024 * 1024
ClipboardHistory.ImageBytes := 48 * 1024 * 1024    ; room for a full 4K screenshot
ClipboardHistory.TotalBytes := 160 * 1024 * 1024
ClipboardHistoryKey := "#v"           ; Win+V, independent of the snap modifier
ClipboardHistory.Start(Shortcut.Hotkey(SnapModifier, ClipboardHistoryKey))
Shortcut.Register(ClipboardHistory.Key)

; ---- shortcut editor ----------------------------------------------------------
; A window that lists every key of this file and changes them: it rewrites the quoted keys here and restarts
; the script (docs/shortcut-editor-design.md). Also in the tray menu: "Edit shortcuts...".
; Keep this section last: reaching ShortcutEditorBind is how a restart after an Apply knows the file loaded.
ShortcutEditorKey := "s"              ; with SnapModifier: opens the shortcut editor
ShortcutEditorBind(SnapModifier, ShortcutEditorKey, A_LineFile)
