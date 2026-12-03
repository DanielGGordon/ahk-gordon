#Requires AutoHotkey v2.0
; keyboard-keys.ahk -- a second set of keys for the window snaps: the chords Dan's QMK keyboards send
; (Ctrl+Shift+Alt+F13 and the like). The actions are the same functions hotkeys.ahk binds; hotkeys.ahk keeps
; its own keys. The shortcut editor does not list or change this file. A chord that hotkeys.ahk already uses
; is skipped here (hotkeys.ahk wins) and named in a tooltip at start.
;
; F13 to F21 are a 3 x 3 block on the keyboards, and where a key sits in the block is where the window goes.
; Three families of modifiers share that block:
;   Ctrl+Shift+Alt   corners = quarters, edges = halves, centre = the whole work area
;   Ctrl+Shift       top and bottom rows = the sixths, middle row = the three column thirds
;   Shift+Alt        two-thirds in the corners, top / bottom third above and below the centre, 25 | 50 | 25
;                    across the middle row
; F22 to F24 hold what does not fit: the multi-window layouts, Middle Third and the layout picker.
; Ctrl+Alt+F13 to F21 belong to something else on the keyboards and are never bound here.
;
; FORMAT -- Keymap Studio reads this file line by line to name and draw the keys that send these chords.
; Keep it that way:
;   - one binding per line:  ["<key>", <action>],   optionally followed by a ; comment
;   - <key>: modifiers ^ (Ctrl) ! (Alt) + (Shift) # (Win), each at most once, then one key name; no $ * ~ < >
;   - <action>: the bare name of a global function: Snap<Layout>, SnapSplit<Split> or SnapOpenPicker, spelled
;     with the same capitals as the function's definition (SnapTopLeftQuarter, not snapTopLeftQuarter)
;   - only blank lines and ; comment lines may sit between the rows; no row spans two lines
;   - the table's closing ] stays alone at the start of its line, as below
;   - keep no other copy of this table in the file, also not one commented out with /* */
KeyboardKeys := [
    ; key          action                      ; where it sits in the 3 x 3 block F13-F21 (F22-F24: extras)
    ; Ctrl+Shift+Alt: a tap on the keyboards' "Windows navigation" layer
    ["^!+F13",     SnapTopLeftQuarter],        ; top left
    ["^!+F14",     SnapTopHalf],               ; top middle
    ["^!+F15",     SnapTopRightQuarter],       ; top right
    ["^!+F16",     SnapLeftHalf],              ; middle left
    ["^!+F17",     SnapFull],                  ; centre
    ["^!+F18",     SnapRightHalf],             ; middle right
    ["^!+F19",     SnapBottomLeftQuarter],     ; bottom left
    ["^!+F20",     SnapBottomHalf],            ; bottom middle
    ["^!+F21",     SnapBottomRightQuarter],    ; bottom right
    ["^!+F22",     SnapSplitTopBottom],        ; extra: two windows, top and bottom
    ["^!+F23",     SnapSplitLeftRight],        ; extra: two windows, side by side
    ["^!+F24",     SnapSplitFourWay],          ; extra: four windows, 2 x 2
    ; Ctrl+Shift: a double tap on that layer
    ["^+F13",      SnapTopLeftSixth],          ; top left
    ["^+F14",      SnapTopCenterSixth],        ; top middle
    ["^+F15",      SnapTopRightSixth],         ; top right
    ["^+F16",      SnapLeftThird],             ; middle left
    ["^+F17",      SnapCenterThird],           ; centre
    ["^+F18",      SnapRightThird],            ; middle right
    ["^+F19",      SnapBottomLeftSixth],       ; bottom left
    ["^+F20",      SnapBottomCenterSixth],     ; bottom middle
    ["^+F21",      SnapBottomRightSixth],      ; bottom right
    ["^+F22",      SnapSplitThreeColumns],     ; extra: three windows, one per column third
    ["^+F23",      SnapSplitSixWay],           ; extra: six windows, 3 x 2
    ; Shift+Alt: the keyboards' "Extra 1" layer
    ["!+F13",      SnapTopTwoThirds],          ; top left
    ["!+F14",      SnapTopThird],              ; top middle
    ["!+F15",      SnapRightTwoThirds],        ; top right
    ["!+F16",      SnapLeftFourth],            ; middle left
    ["!+F17",      SnapCenterHalf],            ; centre
    ["!+F18",      SnapRightFourth],           ; middle right
    ["!+F19",      SnapLeftTwoThirds],         ; bottom left
    ["!+F20",      SnapBottomThird],           ; bottom middle
    ["!+F21",      SnapBottomTwoThirds],       ; bottom right
    ["!+F22",      SnapMiddleThird],           ; extra: the middle row third
    ["!+F23",      SnapSplitWideCenter],       ; extra: three windows, 25 | 50 | 25
    ["!+F24",      SnapOpenPicker],            ; extra: open the layout picker (again: close it)
]
KeyboardKeysBind(KeyboardKeys)
