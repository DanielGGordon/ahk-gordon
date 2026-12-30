# Snapping library

[← All shortcuts](../README.md)

## Use it from your own script

```ahk
#Include lib\snap.ahk

^#!Left::SnapLeftHalf()                    ; the active window
F9::SnapToCell(4, 1, 2, 1, 2)              ; columns 2-3 of a 4-column grid (= SnapCenterHalf)
F10::SnapToCell(3, 3, 2, 2, , , "ahk_exe notepad.exe")   ; the middle cell of a 3 x 3 grid, any WinTitle
F11::Snap.Layout("RightTwoThirds", hwnd)   ; a named layout, for an explicit window handle
```

- Layouts: `#Include lib\snap-split.ahk`, then `SnapSplitLeftRight()` and the other five, or
  `SnapSplit.Apply("SixWay")`; each layout is one row of `SnapSplit.SplitRows` (name, label, the places in
  fill order as names of `Snap.Layouts` or `[cols, rows, col, row, colSpan, rowSpan]`), so a seventh is one
  more row. `SnapSplitBind(modifier, [[key, SnapSplitLeftRight], ...])` binds keys. Apply returns which
  windows it took (`hwnds`, by place) and each one's snap result (`results`); `SnapSplit.Last` holds it.
- Keyboard keys: `#Include scripts\shortcuts\snap-keyboard.ahk`, then `KeyboardKeysBind([["^!+F13", SnapTopLeftQuarter],
  ...])` binds keys that each carry their own modifiers to snaps, layouts or `SnapOpenPicker` (opens or
  closes the picker). Call it after the other bind functions: a chord they bound is skipped
  (`SnapKeyboard.Skipped`, and `Shortcut.KeyboardSkipped` for the shortcut editor); the chords it bound are in
  `Shortcut.Keyboard`.
- Saved arrangements: `#Include scripts\windows\snap-save.ahk`, then `SnapSaveSlot(n)` and `SnapRestoreSlot(n)`;
  `SnapSaveBind(modifier, [[key, "save" | "restore", slot], ...])` binds keys. `SnapSave.File` is the slot
  file, `SnapSave.Notify := false` turns the tooltips off; `SnapSave.Last` holds the latest result (which
  window went where, matched how). Set `SnapSave.BrowserUrls := false` to disable [saved web pages](../scripts/windows/arrangements.md#chrome-and-firefox).
- `SnapToRect(l, t, w, h, win := "A")` (or `Snap.ToRect(rect, win, {square, activate})`) puts a window's
  visible frame on any rectangle of physical desktop pixels, with the same placement, checks and result as
  a grid cell.
- `SnapToCell(cols, rows, col, row, colSpan := 1, rowSpan := 1, win := "A", monitor := 0)` is the one
  function under everything. `win` is `"A"` (the active window), a window handle or any AutoHotkey
  WinTitle; `monitor` 0 means the monitor the window is on.
- Every named layout is one row of the table `Snap.Layouts` (name, label, group, grid and cell), which
  the helpers, the hotkey table and the layout picker read (a new row appears in the picker by itself;
  `Snap.GroupRows` says which families get their own tiles and which open a grid). `Snap.Layout(name, win)`
  snaps to a row by name; `SnapBindHotkeys(modifier, [[key, SnapLeftHalf], [key, "CenterHalf"], ...])`
  binds a table of keys.
- Every call returns a result: `ok` (frame exactly on the cell), `status` (`exact`, `approx`,
  `inexact`, `size-limit`, `fixed-size`, `refused`), `reason`, `cell`, `frame`, `err` (pixels per side), `ms`,
  `moves`, `forced`, `late`, `corners` (`square`, `unchanged`, or `round:line`, see below). `Snap.Last` holds the latest one; `Snap.LogFile := "path"` appends each as a
  JSON line.

Settings (in `hotkeys.ahk`): `Snap.SquareCorners` (default on: square corners while snapped, as Windows
does for its own snapped windows; restored when you drag the window away or the script exits; kept
round only where square corners would leave a 1 px see-through line inside the window's border, see
below),
`Snap.BorderColor` (default off; e.g. `0x757575` gives snapped windows an opaque border so the 2 px seam
between two of them is not tinted by the wallpaper), `Snap.Animate` (default off), `Snap.ForceSize`
(default off; squeezes a window below its own minimum size, its content may break), `Snap.Notify`.

## How it gets the pixels right

Windows 10 and 11 give most windows invisible resize borders (7 px left, right and bottom at 100%,
more at higher scales, 5 for Notepad, 0 for borderless windows), and `WinMove` / `WinGetPos` include
them. The library never assumes a number: at snap time it reads the window rectangle and the visible
frame the compositor reports (`DWMWA_EXTENDED_FRAME_BOUNDS`), in physical pixels (per-monitor DPI aware
for the duration of the call), moves the window with one `SetWindowPos` so that the visible frame lands
on the cell, and reads the frame back. One kind of window is not drawn where that frame says: an app
whose own DPI is above its monitor's (an older, system-DPI-aware app such as Font Viewer or an
AutoHotkey Gui after you lowered the scale, or on a second monitor with a lower scale than the main one)
is shrunk by Windows as a bitmap, and its border is drawn up to 1 px inside the compositor's frame. For
those the library computes where the pixels really are (from the window's DPI, the monitor's and the
window's border size) and puts that on the cell instead; `frame` in the result is that painted frame. Cell edges are computed once per grid (`left + i * width // n`),
so neighbours use the identical coordinate and an uneven width just makes one cell 1 px wider.
Maximized, minimized and Windows-snapped windows are restored straight onto the cell in one
`SetWindowPlacement` call without the restore animation. No `WinMove`, no `A_WinDelay` sleeps.
The full specification is [`docs/design.md`](../docs/design.md).

When a window cannot take its cell exactly, the result says so and the library follows a fixed policy:

| Status | When | What happens |
| --- | --- | --- |
| `size-limit` | the app has a minimum or maximum size (Edge and Task Manager are at least 502 px wide at 100%, Terminal 466, Paint 690 x 493, Calculator 502 px high) | the window keeps the size it insists on, the edge at the screen side is flush, the surplus overlaps the neighbour; it never runs past the work area (in a middle cell such as the middle row third it is pulled back until its far edge meets the taskbar, and overlaps both neighbours); a tooltip says so. `Snap.ForceSize := true` squeezes it instead |
| `fixed-size` | the window cannot be resized at all (dialogs, Character Map) | moved, not resized, anchored the same way |
| `approx` | DPI-virtualized windows (an old app bitmap-stretched by Windows on a scaled screen) that physically cannot reach every pixel | never a gap between neighbours: an inner edge overlaps by 1 px (2 px where 1 would leave the see-through line below); a work-area edge at most 1 px short, never past it; checked on the final frame |
| `approx` | a bitmap-shrunk window (above) whose rectangle crosses the monitor's edge, where Windows rounds its width | painted flush with every edge you can see: the part that does not fit is 1 or 2 px off the screen, never short of a work-area edge; an inner edge may overlap 1 px |
| `inexact` | the same windows when the bounded search ran out (9 tries, 15 where the see-through line is in play, or 250 ms) before reaching that promise; not seen with the normal budget | the closest frame found; `err` says by how much; a tooltip says so |
| `refused` | the desktop, the taskbar, Start, Task View, borderless or hidden windows, a hung app (200 ms probe), an elevated window when the script is not elevated | nothing moves; a tooltip for the cases you can act on |

**Square corners and the see-through line.** Measured on Windows 11 25H2: with square corners
(`DWMWCP_DONOTROUND`), Windows draws a window's border at most 2 px thick but leaves the window's whole
1-logical-pixel border band transparent. Where that band is wider than 2 px, a 1 px line of desktop shows
between the border and the content: on every window at 250% and 300% (Windows' own Win+Arrow snap shows
it too), and on bitmap-stretched windows on the right side for some sizes (at 150%: when the window's
logical width and height are both odd; at 175% and 225%: three of sixteen size classes). Rounded corners
never show it. So the library picks, for a stretched window at 150%, 175% or 225%, a size without the
line (that is the reason for the 2 px case of `approx`), and keeps the corners round (`corners:
"round:line"`) only where no such size exists or the scale is one where every size shows it.
