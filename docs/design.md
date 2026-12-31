# Window snapping library: design

Written 2026-11-11 for stock AutoHotkey v2.0 (tested with v2.0.30 on Windows 11 25H2). This is the
build specification. The evidence behind it is in [`research/borders.md`](research/borders.md) (source
reading), [`research/vm-probe.md`](research/vm-probe.md) (measurements) and section 14 below (what the
design stage measured itself with the prototype [`test/proto.ahk`](../test/proto.ahk)).

Words used throughout, all in physical pixels, all rectangles `left, top, right, bottom` with right and
bottom exclusive:

- **rect**: `GetWindowRect`. Includes the invisible resize borders.
- **frame**: `DwmGetWindowAttribute(hwnd, 9)` (extended frame bounds). What the user sees.
- **insets**: rect minus frame, per side (`l/t/r/b`). Measured per window, never assumed.
- **cell**: the rectangle a snap aims the frame at.
- **work area**: the monitor minus taskbar and docked bars (`rcWork`).

## 1. What "done" means

1. **Pixel perfect.** After a snap the window's frame equals its cell on all four edges. Two windows
   in neighbouring cells therefore meet with 0 px gap and 0 px overlap, and outer cells are flush with
   the work area. The cases where a window cannot take its cell are listed in section 5 and are
   always reported.
2. **Under 400 ms.** From the snap function being entered (the hotkey firing) until the frame sits on
   its final rectangle, for every app kind. Target for ordinary windows: under 100 ms. A correction
   that lands at 400 ms or later is a miss and is reported as one.
3. **Honest.** Every snap returns what it achieved. Nothing is retried forever and nothing is hidden.

Measured with the prototype on the VM (which is slower than a PC): 272 snaps of 25 window kinds from
floating, maximized, minimized and Windows-snapped states took a median of 6.7 ms at 100% and 14.8 ms
at 150%; the worst was 84 ms (Task Manager). Every window that was able to take the size landed exactly.

## 2. Public API

One file to include: `lib/snap.ahk`. Every function takes an optional window (`"A"` = active window,
the default; a HWND; or any AutoHotkey WinTitle) and returns a result object (section 3).

```ahk
SnapToCell(cols, rows, col, row, colSpan := 1, rowSpan := 1, win := "A", monitor := 0)
```

Snaps the window to the cell at column `col`, row `row` (both 1-based, counted from the top left) of a
`cols` x `rows` grid over the work area, spanning `colSpan` columns and `rowSpan` rows. `monitor` 0
means the monitor the window is on; a number is an AutoHotkey monitor number. Invalid grid arguments
(`col + colSpan - 1 > cols` and the like) throw `ValueError`: that is a programming error, not a
window problem.

Named helpers, each `Name(win := "A")` and each one line on top of `SnapToCell`:

| Helper | Grid (cols x rows) | Cell: col, row, colSpan, rowSpan |
| --- | --- | --- |
| `SnapLeftHalf`, `SnapRightHalf` | 2 x 1 | 1,1 and 2,1 |
| `SnapTopHalf`, `SnapBottomHalf` | 1 x 2 | 1,1 and 1,2 |
| `SnapLeftThird`, `SnapCenterThird`, `SnapRightThird` | 3 x 1 | 1,1 / 2,1 / 3,1 |
| `SnapLeftTwoThirds`, `SnapRightTwoThirds` | 3 x 1 | 1,1,2,1 and 2,1,2,1 |
| `SnapTopThird`, `SnapMiddleThird`, `SnapBottomThird` | 1 x 3 | 1,1 / 1,2 / 1,3 |
| `SnapTopTwoThirds`, `SnapBottomTwoThirds` | 1 x 3 | 1,1,1,2 and 1,2,1,2 |
| `SnapTopLeftQuarter`, `SnapTopRightQuarter`, `SnapBottomLeftQuarter`, `SnapBottomRightQuarter` | 2 x 2 | 1,1 / 2,1 / 1,2 / 2,2 |
| `SnapLeftFourth`, `SnapCenterHalf`, `SnapRightFourth` | 4 x 1 | 1,1 / 2,1,2,1 / 4,1 (25% \| 50% \| 25%; added 2026-11-11 on Dan's request) |
| `SnapTopLeftSixth`, `SnapTopCenterSixth`, `SnapTopRightSixth` | 3 x 2 | 1,1 / 2,1 / 3,1 |
| `SnapBottomLeftSixth`, `SnapBottomCenterSixth`, `SnapBottomRightSixth` | 3 x 2 | 1,2 / 2,2 / 3,2 |
| `SnapFull` | 1 x 1 | 1,1 (the whole work area, without maximizing) |

A hotkey line reads `^#!Left::SnapLeftHalf()`. A custom cell reads `SnapToCell(4, 1, 2, 1, 2)` (the
middle half of four columns).

`SnapBindHotkeys(modifier, table)` registers a table of `[key, function]` pairs (section 9).

Implementation shape: a class `Snap` with static methods and static settings; the functions above are
global one-line wrappers, for example `SnapLeftHalf(win := "A") => Snap.Layout("LeftHalf", win)`.

**One layout table.** Every named layout is one row of `Snap.Layouts` (`name`, `label`, `group`,
`cols`, `rows`, `col`, `row`, `colSpan`, `rowSpan`; `Snap.LayoutIndex` maps names to rows), and
`Snap.Layout(name, win := "A", monitor := 0)` snaps to a row. The helpers, the hotkey table (whose
action may be a helper or a layout name) and the planned picker GUI all read this one table, and
every entry point takes an explicit window handle, because the picker will hold the focus itself.

## 3. Result and settings

### Result object

| Field | Meaning |
| --- | --- |
| `ok` | true only when the frame equals the cell on all four edges |
| `status` | `exact`, `approx`, `inexact`, `size-limit`, `fixed-size` or `refused` (section 5) |
| `reason` | for `refused`: `no-window`, `picker` (the picker's own panel, section 7), `shell`, `hidden`, `child`, `cloaked`, `no-frame`, `no-activate`, `busy`, `access-denied`, `failed:<Win32 error>` |
| `hwnd` | the window |
| `cell`, `frame` | wanted and achieved frame, `{l, t, r, b}`. `frame` is the visible frame: the DWM frame, except for a bitmap-shrunk window, where it is the part Windows really paints (section 5, fix round 3) |
| `err` | `{l, t, r, b}`, pixels by which the frame sticks out past the cell on that side (negative = falls short) |
| `ms` | QueryPerformanceCounter time from function entry to the read-back that confirmed the final frame |
| `moves` | number of positioning calls made (`SetWindowPlacement` + `SetWindowPos`) |
| `forced` | true when `ForceSize` pushed the window below its own minimum |
| `late` | true when the deferred re-check had to correct the window (section 4, step 12); `ms` then runs to the end of that correction |
| `corners` | `square` (attribute 33 set to 1), `unchanged` (`SquareCorners` off, or no DWM), `round:line` (left round because square corners would show the see-through line of section 8); added in fix round 2 |

`Snap.Last` holds the most recent result. When `Snap.LogFile` is set, every result is appended to it as
one JSON line (the tests read this).

### Settings (static properties of `Snap`, set in `hotkeys.ahk`)

| Setting | Default | Effect |
| --- | --- | --- |
| `Snap.SquareCorners` | `true` | square the corners of a snapped window; restored on un-snap (section 8) |
| `Snap.BorderColor` | `""` | `""` leaves the window border alone; `0xRRGGBB` makes it that opaque colour while snapped |
| `Snap.Animate` | `false` | `false` suppresses Windows' restore animation when a maximized or minimized window is snapped |
| `Snap.ForceSize` | `false` | `true` pushes a window below its own minimum size instead of letting it overlap |
| `Snap.Notify` | `"problems"` | `"problems"`: tooltip for 1.5 s when a snap is refused for `busy`, `access-denied`, `no-frame`, `failed`, or ends `size-limit` or `inexact`; `"off"`: never |
| `Snap.LogFile` | `""` | path of a JSON-lines log, empty = no log |
| `Snap.BudgetMs` | `400` | the miss threshold used in results and tests |
| `Snap.MaskAlt` | `true` | one Ctrl key event pair while Alt is held at snap time, so Alt's release shows no key tips (section 9); `false` = none. Added in fix round 2 |
| `Snap.Trace` | `""` | an Array to collect the tries of the line-aware virtualized search (`test/virtprobe.ahk`); `""` = off |

## 4. The placement algorithm

No `WinMove`, `WinGetPos`, `WinRestore` or `WinMaximize` anywhere in this path: they use the rect, and
each sleeps `A_WinDelay` (100 ms by default). Everything is `DllCall`. `#DllLoad "dwmapi"` once at the
top of the library.

**Step 0 (fix round 2).** If Alt is down (`GetAsyncKeyState(VK_MENU)`), send one Ctrl key event pair
with one `SendInput` call before anything else (`Snap.MaskAlt`); section 9 says why.

The whole function body runs under `Critical "On"` (previous setting restored on exit), so a second
hotkey, the deferred re-check and the un-snap hook wait until the current snap is finished.

**Step 1. Physical pixels.** `old := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")`; if it
returns 0 try `-3`. Restore `old` in `finally`. Every later step runs inside this context. Timer and
hook callbacks of the library enter it the same way.

**Step 2. Housekeeping.** Sweep the tracked windows (section 8): forget closed ones, un-snap moved ones.

**Step 3. Resolve and check the window.** An integer `win` is used as the HWND as it is; anything
else goes through `WinExist(win)`. Apply the eligibility rules of section 7. A failure returns
`refused` with the reason; nothing has been touched.

**Step 4. Is it responsive?**
`DllCall("SendMessageTimeoutW", "ptr", hwnd, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 200, "ptr*", &r := 0, "ptr")`
(`WM_NULL`, `SMTO_ABORTIFHUNG`, 200 ms). A return of 0 means the window's thread is not answering:
return `refused` / `busy`. Reason: `SetWindowPos` is synchronous and would hang the hotkey for as long
as the app is stalled. Measured on a stalled window: the probe gave up after 203 ms, while
`IsHungAppWindow` still said "not hung" 2.5 s into the stall, so that function is not a substitute.
On a healthy window the probe cost 0.04 to 4.2 ms (272 snaps).

**Step 5. Monitor and work area.** `monitor = 0`: `hmon := MonitorFromWindow(hwnd, 2)`
(nearest; for a minimized window Windows uses its restore rectangle), then `GetMonitorInfoW` (40-byte
`MONITORINFO`, first DWORD 40; `rcMonitor` at offset 4, `rcWork` at offset 20). `monitor = n`:
`MonitorGet(n, ...)` and `MonitorGetWorkArea(n, ...)`. Keep both rectangles: step 8 needs the
difference.

**Step 6. The cell, from shared edges.** With work area `L, T, R, B`, `W = R - L`, `H = B - T`:

```
EdgeAt(start, len, n, i) = start + (i * len) // n          ; integer division, i = 0 .. n
cell.l = EdgeAt(L, W, cols, col - 1)        cell.r = EdgeAt(L, W, cols, col - 1 + colSpan)
cell.t = EdgeAt(T, H, rows, row - 1)        cell.b = EdgeAt(T, H, rows, row - 1 + rowSpan)
```

One formula, no separate width calculation. Consequences: the first edge is exactly `L` and the last
exactly `R`; neighbours use the identical number for their shared edge; cells of one grid differ in
size by at most 1 px (1280 / 3 gives 426, 427, 427); and grids agree with each other wherever they
should (`EdgeAt(L, W, 2, 1)` is the same number for halves and quarters, the thirds' edges are the
sixths' column edges). Measured on an odd work area of 1219 x 711: edges `61, 670, 1280` and
`61, 467, 873, 1280`, 0 gap pixels and 0 overlap in 2 x 2 and 3 x 2.

**Step 7. Read the state.** `IsIconic`, `IsZoomed`, `IsWindowArranged` (in `try`: user32, Windows 10
1903 and later), and `sizable := style & WS_THICKFRAME (0x40000)`.

**Step 8. Leave minimized, maximized and arranged, in one call.** Only when one of the three is set.

1. Guess the insets: minimized `0/0/0/0` (insets read from a minimized window are wrong); maximized
   `d/0/d/d` with `d` = the smallest of the measured left, right and bottom insets less one border width
   (`_BorderPx`, 1 px at 100%, 2 px at 150%); arranged the measured insets (they are the floating
   insets, so this call lands exactly). Why `d` (fix round 1 of section 19): a maximized window draws no
   border, so its frame is the work area and its insets are one border wider than once it is restored;
   restored windows always have top 0. Measured at 150% (`test/insetprobe.ahk`): every test app 11/11/11/11
   maximized and 9/0/9/9 restored, Notepad 11/11/11/9 and 7/0/7/7. Before, the guess was the measured
   insets with `t := 0`, so every maximized window came out one border too large and step 9 had to move
   it again, which for a heavy app is a second relayout (Windows Terminal: up to 80 ms). A wrong guess
   still only costs that corrective move.
2. Unless `Snap.Animate`: `DwmSetWindowAttribute(hwnd, 3, 1)` (`DWMWA_TRANSITIONS_FORCEDISABLED`).
3. `GetWindowPlacement` into a 44-byte `WINDOWPLACEMENT` (length 44 at offset 0). Set `flags`
   (offset 4) to 0, `showCmd` (offset 8) to `1` (`SW_SHOWNORMAL`) for a minimized window and `4`
   (`SW_SHOWNOACTIVATE`) otherwise, and `rcNormalPosition` (offset 28) to the cell grown by the guessed
   insets. For a window that is not `sizable` keep the width and height already in
   `rcNormalPosition` and position it with the anchor rule of section 5.
   Placement coordinates are **workspace** coordinates unless the window has `WS_EX_TOOLWINDOW`
   (0x80): subtract `(rcWork.left - rcMonitor.left, rcWork.top - rcMonitor.top)`.
   `SetWindowPlacement`. A return of 0 with `A_LastError = 5` is `refused` / `access-denied`.
4. (Added by the build stage.) For a window that was minimized: if it is not the foreground window
   now, `SetForegroundWindow`. Measured: a minimized `+ToolWindow` Gui came back from `SW_SHOWNORMAL`
   restored but inactive and behind other windows; every other kind was activated by the call itself.
5. Unless `Snap.Animate`: set attribute 3 back to 0. (The attribute cannot be read, so an app that had
   switched its own transitions off gets them back.)

Why this call: it clears all three states at once, including "arranged", which `WinGetMinMax` cannot
see and a plain move does not clear; and the window goes straight to the cell instead of jumping to
its old floating position first. Why no animation by default: with the animation the pixels reached
the final rectangle 340 to 370 ms after the call for maximized windows and 248 to 273 ms for
minimized ones (8 apps); with it suppressed, 36 to 132 ms. The frame the DWM reports is final as soon
as the call returns in both cases; only the picture lags.

**Step 9. Measure, move, read back.** At most 3 rounds; one is the normal case.

1. Read rect and frame; `ins = rect - frame` per side. If the frame call fails, insets are 0. "Frame" here
   and everywhere below is the visible frame (`_ReadFrame`): the DWM frame, except for a bitmap-shrunk
   window, where it is the painted frame of section 5 (fix round 3).
2. `want`: for a `sizable` window, the cell grown by `ins`. Otherwise the current size at the anchor
   position (section 5), with `SWP_NOSIZE`. (Fix round 1 of section 19) When `Snap.Prestage` saw this
   window refuse a smaller size on a plain move moments ago (at least 8 px over what it was asked for,
   within the last second, and still that size), `want` is that kept size at the anchor position at once, instead of the cell followed by a
   second move back inside the work area.
3. If the rect already equals `want`, stop (this is the normal outcome after step 8 for an arranged
   window).
4. `SetWindowPos(hwnd, 0, want.l, want.t, want.w, want.h, 0x0214)`
   (`SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER`; add `0x0001` for `SWP_NOSIZE`). Synchronous.
   A return of 0: `refused` / `access-denied` when `A_LastError = 5`, else `failed:<error>`.
5. Read frame and insets again. Frame equals cell: done, `exact`. Insets unchanged: the window
   refused the size; leave the loop. Insets changed (the window crossed to a monitor with another
   DPI, or left a state): next round with the new insets.
6. Do not start a round once 250 ms have passed since entry.

Measured: the frame read immediately after `SetWindowPos` returned was the final one in all 272
prototype snaps and in all 264 moves of the earlier probe; no prototype snap needed a second round
and a second round never changed a normal window in the probe. The loop exists for DPI changes, not
for retrying.

**Step 10. When the frame is not the cell.** Section 5 decides, in this order: fixed-size, virtualized
(stretched or shrunk), size limit. A bitmap-stretched window whose frame is on the cell also goes through the virtualized
search when its size would show the see-through line of section 8 under square corners.

**Step 11. Cosmetics and tracking.** For every status except `refused`: apply the corner and border
settings (square corners only where they leave no see-through line, section 8) and record the window
with its final frame. The deferred re-check repeats this step after a correction.

**Step 12. One deferred re-check.** `SetTimer(check, -100)`. If, 100 ms later, the window still exists,
is not minimized or maximized, has not been snapped again or grabbed by the user, and its frame is no
longer the one recorded at step 11, run steps 9 and 10 once more, set `late := true`, extend `ms` to
the end of that correction, and log it. If that `ms` is 400 or more the log line says `miss`. This is
a safety net only: no late change was seen in 272 prototype snaps or in the 1.2 s traces of the probe.
The tests include a window built to move late so the net is exercised.

**Step 13. Report.** Fill the result, store `Snap.Last`, append to the log, show the tooltip if
`Snap.Notify` asks for it.

### Time budget

| Stage | Hard limit | Measured on the VM |
| --- | --- | --- |
| Eligibility, monitor, cell | none needed | under 1 ms |
| Responsiveness probe | 200 ms, then `refused` / `busy` | 0.04 to 4.2 ms; 203 ms on a stalled window |
| Leaving a state (step 8) | one call | 2 to 52 ms |
| Measure, move, read back (step 9) | 3 rounds, none started after 250 ms | whole snap: median 6.7 ms, worst 82 ms at 100%; median 14.8 ms, worst 84 ms at 150% |
| Virtualized search (section 5) | 10 moves (16 when the line of section 8 is in play), none started after 250 ms | 18 to 121 ms; 3 to 85 ms with the line rule (fix round 2) |
| Deferred re-check | one correction at +100 ms | never triggered |
| **Whole snap** | **under 400 ms; target under 100 ms** | **worst 84 ms (API); pixels final by 132 ms** |

Hotkey to frame-on-cell, timed by a second process polling the DWM frame: 4 ms median, 11.9 ms worst
(50 presses, all 25 default keys, Registry Editor and File Explorer).

## 5. Windows that cannot take the exact size

Status after step 9, first match wins.

| Status | When | What the library does | What is guaranteed |
| --- | --- | --- | --- |
| `exact` | frame equals cell | nothing more | 0 px on every edge |
| `fixed-size` | no `WS_THICKFRAME` (dialogs, fixed tool windows) | moves only, keeps the size, anchors | the anchored edges are flush unless that would push the window past the far work-area edge; inside the work area; size untouched |
| `approx` | DPI-virtualized window (below) that cannot reach the pixel | bounded search | never a gap between neighbours: an inner edge 0 or +1 px over the cell, +2 only where the search avoided the see-through line of section 8; a work-area edge 0 or -1, never outside the work area. Checked on the final frame, not assumed |
| `inexact` | DPI-virtualized window whose bounded search stopped (ninth try or 250 ms) before reaching the `approx` promise | keeps the cheapest frame the search found | nothing beyond `err`, which says by how much; `Snap.Notify` shows it |
| `size-limit` | the app's minimum or maximum size (`WM_GETMINMAXINFO`) | keeps the size the app allows, anchors | the anchored edges are flush unless that would push the window past the far work-area edge; inside the work area; the surplus overlaps inward |
| `refused` | not snappable, busy, or access denied | nothing | nothing moved |

**Anchor rule**, per axis, for a window whose frame is `fw` x `fh` instead of the cell:

```
x = cell.l                                   ; default: keep the left edge
if cell.r = work.r and cell.l != work.l      ; cell touches only the right work-area edge
    x = cell.r - fw                          ; keep the right edge
x = Min(x, work.r - fw)                      ; never past the right work-area edge
x = Max(x, work.l)                           ; never push the title bar off the monitor (wins last)
```

and the same for `y` with top and bottom. So an oversized window stays inside the work area and
overlaps its inner neighbour; an undersized one leaves its space on the inner side. In a cell that
touches neither work-area edge of an axis (the middle row third, the centre column third, the centre of
a 3 x 3 grid) the kept edge is the left / top one only while the window still fits before the far
work-area edge; otherwise the window is pulled back until its far edge is flush with the work area, and
then overlaps both neighbours. Round 1 of verification found the `Min` line missing: Calculator
(minimum height 750 px at 150%) in the middle third at 1920 x 1080 ran 78 px under the taskbar, and
Character Map, Paint and any fixed-size window did the same at 1360 x 768 (scenario 31 now covers it).
Only a window larger than the whole work area still crosses its right / bottom edge. If the frame is not
already at `(x, y)`, one `SetWindowPos` with `SWP_NOSIZE` (`0x0215`) to `(x - ins.l, y - ins.t)`.
Windows' own snap does the same for the left edge (Paint's "half" is 690 px wide under Win+Left).

**Minimum sizes are real and common on small screens** (100%: Edge and Task Manager 502 px wide,
Terminal 466, Paint 690 x 493, VS Code 402 x 271, Calculator 502 px high; they grow with the scale).
On a 1280-wide screen a third is 427 px, so Edge in a third overlaps by 75 px. `Snap.ForceSize := true`
makes the library repeat the move once with `SWP_NOSENDCHANGING` (flags `0x0614`), which skips the
app's size check: all 11 kinds tried took 300 x 200 and kept it. It is off by default because the
content suffers (at 300 x 200 Edge drew no title bar or tabs at all, Paint lost its canvas, Calculator
its display). With it on, the result carries `forced: true`.

**DPI-virtualized windows.** A window whose own DPI is below its monitor's
(`GetDpiForWindow(hwnd) < GetDpiForMonitor(hmon, 0)`) is bitmap-stretched by Windows and can only sit
on a coarser grid: at 150% it reaches two of every three pixel coordinates. Examples: DPI-unaware apps
on a scaled monitor, and system-aware apps (AutoHotkey Guis, Font Viewer) after the scale changed or on
a second monitor with a different scale. For these only, when step 9 did not land exactly and no edge
is more than 2 px off (more than that is a size limit, handled as one):

1. `base` = the cell grown by the insets measured before the first move.
2. Candidates, tried in this order, each moving the requested low edge by the first number and the
   high edge by the second, on both axes at once:
   `(0,0) (0,+1) (-1,0) (-1,+1) (+1,0) (0,-1) (+1,+1) (-1,-1) (+1,-1)`.
3. After each `SetWindowPos`, read the frame and cost each axis: per pixel, a gap on an inner edge or
   a spill past a work-area edge costs 3; an overlap on an inner edge or a shortfall at a work-area
   edge costs 1. Keep the cheapest candidate per axis. An axis is finished when its cost is 1 or less.
4. Stop when both axes are finished, after the ninth candidate, or when 250 ms have passed. If the
   last request is not the cheapest pair, make one more call with the cheapest pair.

**With the see-through line (fix round 2).** When `SquareCorners` is on and the window's stretch ratio
is one where only some logical sizes show the line of section 8 (150%, 175%, 225%), the search is
`_VirtualSearchPairs`: six more candidates `(0,+2) (-2,0) (+1,+2) (-2,-1) (-1,+2) (-2,+1)`; after each try
the logical size is read back (`round(rect * windowDpi / monitorDpi)`), and because the two axes answer
independently, any tried x request is combined with any tried y request. The chosen pair is the
cheapest by the cost above plus 1.5 for a size with the line. In effect: a size without the line within
1 px; else one without the line with a 2 px overlap at an inner edge (hidden under the neighbour); else
the line within 1 px, and step 11 then leaves that window's corners round. A gap is never accepted to
avoid the line. It stops when a pair without the line has both axes at cost 1 or less, after the 15th
try, or at 250 ms. Measured at 150% on the unaware test window over 13 layouts: every one ended
without the line and with square corners; LeftHalf, CenterHalf and the fourths needed the extra
candidates (16 moves, 30 to 85 ms), the thirds and sixths 3 or 4 moves.

Measured at 150% on five virtualized window kinds and eight cells (the prototype ran all nine
candidates instead of stopping early): 24 of 40 exact, the other 16 ended 1 px over an inner edge or
1 px short of a work-area edge; none left a gap between neighbours; at most 10 calls and 121 ms.
A 1 px overlap is hidden under the neighbour; such windows also paint up to 1 px outside their frame.
This is the only case where the library accepts a non-zero error, and the result says `approx`
(+2 at an inner edge since fix round 2, see below).

The search can stop before both axes reach cost 1 (ninth try or 250 ms), and cost alone does not
decide the promise, so after the search the library checks the final frame against it, side by side:
on an inner edge the error must be 0 to +2 (+1 before fix round 2), on a work-area edge 0 or -1. Only then is the status
`approx`; otherwise it is `inexact`, with the cheapest frame found. Scenario 32 makes the search stop
after one try on purpose (clock already past 250 ms): 12 of 31 such snaps at 150% ended with a 1 px
inner gap or a 1 to 2 px miss, every one reported `inexact`, which the code before round 1 would have
called `approx`. With the normal budget (scenario 22) every virtualized snap met the promise.

**Bitmap-shrunk windows (fix round 3).** The mirror case: a window whose own DPI is ABOVE its monitor's
(`GetDpiForWindow(hwnd) > GetDpiForMonitor(hmon, 0)`): a system-aware app (Font Viewer, any AutoHotkey Gui)
after the scale went down, or on a second monitor with a lower scale than the primary. Windows scales its
bitmap down. Every rect size and position is reachable away from the monitor edges (72 positions and
widths in a row, each landed exactly), but the DWM frame is not what the user sees: measured on six DPI
pairs (120/96, 144/96, 144/120, 168/96, 168/120, 168/144) with Font Viewer and three Gui kinds, Windows
draws its own border (`T` = 1 px at 96 and 120 DPI, 2 at 144 and 168) just outside the scaled content,
which begins `ceil(B * k)` inside the rect, where `B` is the window's sizing border at its own DPI
(`AdjustWindowRectExForDpi`) and `k` = monitor DPI / window DPI; the DWM frame sits `round((B - Tw) * k)`
inside the rect (`Tw` = the border at the window's DPI). So the painted edge is
`Max(frame inset, ceil(B * k) - T)` inside the rect on every side whose inset is not 0 (left, right and
bottom; the top inset is 0 and paints from the frame). At 144/120, 120/96 and 144/96 that leaves the
frame's outermost pixel transparent on three sides, which is the round-3 verifier's 1 px desktop lines; at
168/144 and for the caption-less Gui at 120/96 the two agree. The model matched the screen at every one of 1,712
swept placements over the six pairs (`test/shrinkprobe.ahk <kind> phys|ylogical`, 32 to 72 per kind and
pair) and 320 random ones at 168/144 and 144/120 (`shrinkprobe.ahk <kind> model`; at 120/96 the 7 of 160
that differed were rects running under the taskbar, where the probe cannot see the paint, and the probe now
keeps inside the work area). Where the frame inset the model predicts is not the measured one (a system-aware app that
draws its own frame; none was available to test), the paint is taken to be 1 px inside the frame on that
side, which errs towards a hidden 1 px overlap, never a gap.

`_ReadFrame` returns that painted frame, so steps 9 to 12 aim it, not the DWM frame, at the cell, record
it and report it in `frame` and `err`; the DWM frame then overlaps each neighbour's frame by 1 px, which
nothing shows. Near the monitor edge Windows rounds the width of a shrunk window whose rect crosses it
(asked for 976 px at x = -8, it took 977), so step 10 runs the pair search of the line rule above (15
candidates, both axes combined, no line term) with its own costs: a gap on an inner edge or a shortfall
at a work-area edge costs 3 per pixel (a shrunk window paints exactly its visible frame, so that is a
line of desktop), an inner overlap 1, a spill past a work-area edge 0.25 when it is off screen (the
work-area edge is the monitor's and no monitor lies beyond, `_Offscreen`) and 2 otherwise; it stops when
both axes cost 0.5 or less. Its `approx` promise: inner edges 0 to +2, work-area edges 0, or +1 / +2 off
screen only; never short. Measured at 144/120 on the caption-less Gui, all 28 layouts: 4 exact, 24 `approx`
with every visible edge on its pixel and 1 or 2 px off screen, 1 to 12 moves, at most 109 ms; the other
three kinds `exact` in 28 of 28 each, 1 move, at most 23 ms.

**Not in this version:** resizing the neighbour to absorb another window's surplus. It needs the
library to manage a layout, not single windows.

## 6. Monitors and DPI

- **Which monitor.** The one the window is mostly on (`MONITOR_DEFAULTTONEAREST`), or the one named
  by the `monitor` argument. A window never changes monitor unless the caller asks.
- **Coordinate space.** Everything happens in a per-monitor-v2 thread context, so the rect, the
  frame, the work area and `SetWindowPos` share one space of physical pixels on every monitor.
  Without it a stock v2.0 script (system-aware) computes nonsense insets as soon as the window's
  monitor differs from the system DPI (measured: 50 px off at 150% in an unaware context).
- **Mixed DPI.** When a snap moves a window to a monitor with another scale, the app resizes itself
  and its insets change; step 9 notices the changed insets and runs a second round. **Not measured:**
  the VM has one monitor. A system-aware app on a monitor with a lower scale than the primary is
  bitmap-shrunk there; the library handles that state (section 5, fix round 3), which the tests produce
  by lowering the scale under open windows, not with a second monitor.
- **Taskbar and docked bars.** The cell grid covers `rcWork`, wherever the taskbar is.
  `SetWindowPos` takes screen coordinates; only `SetWindowPlacement` needs the workspace offset of
  step 8. Measured with an app bar docked on top (work area `0,40 1280x712`) and on the left
  (`60,0 1220x752`): 32 snaps from floating, maximized, arranged and minimized, all exact.
  An auto-hide taskbar was not measured (its work area is the whole monitor).
- **Scale or resolution changes while windows are snapped.** The library is not a tiling manager: it
  does not re-snap. The next sweep forgets windows that are no longer on their cell.

## 7. Windows that are skipped or handled specially

Eligibility, checked in this order; the first hit returns `refused` with that reason.

| Reason | Test |
| --- | --- |
| `no-window` | `WinExist` returned 0, or `IsWindow` is false |
| `shell` | `hwnd` is `GetDesktopWindow()` or `GetShellWindow()`, or its class is `Progman`, `WorkerW`, `Shell_TrayWnd` or `Shell_SecondaryTrayWnd` |
| `hidden` | no `WS_VISIBLE` (0x10000000) |
| `child` | `WS_CHILD` (0x40000000), or `GetAncestor(hwnd, 2) != hwnd` |
| `no-activate` | `WS_EX_NOACTIVATE` (0x08000000) |
| `cloaked` | `DwmGetWindowAttribute(hwnd, 14)` is non-zero (other virtual desktop, suspended Store app) |
| `no-frame` | neither `WS_THICKFRAME` (0x40000) nor a full `WS_CAPTION` (`style & 0xC00000 = 0xC00000`) |

Two more rows apply to every caller: `picker` (the window is in `Snap.Exclude`, a map of this script's
own windows that are never a target; the picker registers its panel there) is checked right after
`no-window`. `Snap.Eligibility(hwnd, true)` adds what Alt+Tab leaves out, for the multi-window layouts
of section 19: `tool-window` (`WS_EX_TOOLWINDOW` without `WS_EX_APPWINDOW`), `owned` (an owner window
without `WS_EX_APPWINDOW`: a dialog or palette), `minimized`, `off-screen` (on no monitor). The picker and
the single-window snap use the base rule; there is one rule, in one function.

Checked against every top-level window of the VM (206 windows, 25 test kinds): the desktop
(`Progman`), the taskbar, the Start menu (`Windows.UI.Core.CoreWindow`, style `0x94000000`) and Task
View (`XamlExplorerHostIslandWindow`) are all refused, by `shell` or `no-frame`; every real app window
passes. Full-screen video and games drop their caption and frame and are refused by `no-frame`.

Handled specially:

| Window | Handling |
| --- | --- |
| Maximized, minimized, arranged by Windows | step 8 clears the state. After a snap the window is a plain floating window: `IsZoomed`, `IsIconic` and `IsWindowArranged` are all 0 (measured, 200 snaps). A minimized window is restored and activated; nothing else changes activation or z-order |
| Not resizable (Character Map, default AutoHotkey Gui, fixed tool windows) | `fixed-size`: moved, not resized. A plain move would stretch them and their content does not adapt |
| Tool windows (`WS_EX_TOOLWINDOW`) | snapped like any other window if they pass the table above (Windows' own snap ignores them). Their placement uses screen coordinates (step 8) |
| Caption-less resizable windows, Chromium, Electron, UWP frame hosts, consoles, Terminal | no special case: measured insets and one move were exact for all of them. Consoles and Terminal did not quantize to character cells |
| Stalled or hung apps | `refused` / `busy` after 200 ms (step 4) |
| Elevated windows, script not elevated | expected: `SetWindowPos` fails with error 5, result `refused` / `access-denied`, tooltip says so. **Not measured:** UAC is off on the VM. Remedy in section 9 |
| DPI-virtualized windows | section 5 |

## 8. Corners, borders, shadows

**Corners.** Windows 11 rounds the corners of floating windows, and the desktop shows through where
cells meet: 326 desktop pixels in a 3 x 2 grid at 100%, 527 at 125%, 756 at 150%. Windows squares the
corners of windows it snaps itself. With `Snap.SquareCorners` (default on) the library does the same:
`DwmSetWindowAttribute(hwnd, 33, 1)` (`DWMWA_WINDOW_CORNER_PREFERENCE` = `DWMWCP_DONOTROUND`), after a
successful move. Measured: `S_OK` on every other process's window tried, corner pixels drop to 0, and
the frame and insets do not change. The previous value is read first with `DwmGetWindowAttribute`
(VS Code sets 2 on itself) and saved; a failed read counts as 0. On Windows 10 the call fails and is
ignored.

**The see-through line (fix round 2).** Square corners are not free. Measured on Windows 11 25H2 at
1920 x 1080 and 3840 x 2160: with `DWMWCP_DONOTROUND` the DWM draws a window's border at most 2 px
thick, but the window leaves its whole 1-logical-pixel border band transparent. Where that band is wider
than 2 px a 1 px line of desktop shows between the border and the content:

- every window (Registry Editor, Notepad, a per-monitor Gui) at 250% and 300%, on all four sides, where
  `DWMWA_VISIBLE_FRAME_BORDER_THICKNESS` (37) reads 3; not at 200% or 225% (it reads 2). Windows' own
  Win+Left snap at 300% shows the same line inside its opaque border;
- bitmap-stretched windows (DPI-unaware, or system-aware at another scale), on the right side only, for
  some logical window sizes `w x h` (the rect, invisible borders included): at 150% when `w` and `h` are
  both odd; at 175% for `(w mod 4, h mod 4)` in `(1,2) (2,2) (2,3)`; at 225% in `(2,0) (3,0) (2,3)`;
  never at 125% or 200% (12 x 12 sizes each); always at 250% and 300%. Same at 150% for Font Viewer
  (system-aware); never for the caption-less resizable Gui;
- with rounded corners (0, 2 or 3) the line never showed: the DWM's rounded border covers the band.

This is the verifier's round-2 defect: the 1 px desktop column in the unaware window's left, centre and
right third at 150% was this line (logical size 441 x 679, both odd). The DWM frame bounds do not move,
so a frame check cannot see it; only pixels can.

What the library does (`_SquareLeavesLine`, `_StretchLine`): at the stretch ratios where only some sizes
show the line, the virtualized search picks a size without it (section 5); square corners are applied
only when the final size does not show the line; otherwise the window keeps the corners it had and the
result says `corners: "round:line"` (round corners show a little desktop at the corner, a line shows it
along the whole side). Ratios not in the table (for example a 120-DPI system-aware window on a 144-DPI
monitor) were not measured and count as "always". There is no script-side way to make the DWM draw a
thicker square border: `DWMWA_BORDER_COLOR` changes only the colour (measured, the line stays), and a
fork of AutoHotkey cannot change what the DWM draws for another process's window.

**Border.** Left alone by default. A floating window's outermost frame pixel (2 px at 150%) is a
translucent border, so the 2 px seam between two snapped windows is tinted by the wallpaper; it is not
a gap (both frame pixels belong to the windows), and it is how Windows draws any floating window.
`Snap.BorderColor := 0x757575` sets `DWMWA_BORDER_COLOR` (34) to that colour (as a COLORREF,
`0x00BBGGRR`) and makes the seam opaque, which is what Windows' own snap shows in the light theme.
Never use "no border" (`0xFFFFFFFE`): on classic windows it opens a real 1 px gap (measured, 3,230 gap
pixels in a 3 x 2 grid). Dark theme and accent-coloured borders were not measured, which is the reason
this stays opt-in.

**Shadow.** Never touched. The active window's shadow falls on its neighbours; that is shading, not
overlap, and the gap test is built to ignore it.

**Restore on un-snap.** The library keeps a map `hwnd -> {frame, corner, border}` of the windows it
snapped (`corner` = the saved preference; a window that is snapped again while tracked keeps the value
saved the first time, because attribute 33 now reads 1). A window is un-snapped, its corner preference set back to
the saved value and its border colour to `0xFFFFFFFF` (default), when:

1. the user moves or resizes it: a WinEvent hook on `EVENT_SYSTEM_MOVESIZESTART..END`
   (`SetWinEventHook(0x000A, 0x000B, 0, cb, 0, 0, 0)`, out of context, `cb := CallbackCreate(fn, "F", 7)`),
   installed when the first window is tracked and removed (`UnhookWinEvent`, `CallbackFree`) when the
   map is empty. The callback does one thing: `SetTimer(() => Snap.OnMoveSize(event, hwnd), -1)`. The
   work happens in that timer thread, which `Critical` holds back, so it can never run in the middle
   of a snap. On END, if the frame differs from the recorded one, the window is un-snapped. START
   cancels a pending deferred re-check for that window. Measured: both events arrive for a mouse drag
   of another process's window;
2. the next snap call finds it somewhere else (the sweep of step 2: not minimized, not maximized,
   frame differs). This covers moves that raise no move/size event; measured, Win+Arrow raises none;
3. the script exits or reloads (`OnExit`): everything is restored, so nothing outlives the script.

A snapped window that is maximized or minimized stays tracked: Windows squares maximized windows
anyway, and restoring it puts it back on its cell. A closed window is dropped by the sweep.

Limits, stated plainly: a window moved by something other than the user's mouse or keyboard move/size
(another tool, Windows' own snap) keeps square corners until the next snap call or until it is dragged;
if the script is killed rather than exited, snapped windows keep square corners until they are closed;
the border colour cannot be read back, so un-snap sets it to the system default even if the app had
chosen its own.

## 9. Hotkeys

`hotkeys.ahk` is the one place to edit. The modifier is one line, the keys one table.

```ahk
; ---- window snapping --------------------------------------------------------
Snap.SquareCorners := true
Snap.Animate := false

SnapModifier := "^#!"                 ; Ctrl+Win+Alt. Change this line to move every snap key.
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
```

`SnapBindHotkeys` calls `Hotkey(modifier key, (*) => fn())` for each row, creating each closure in a
helper function so every hotkey captures its own `fn`.

**Releasing Alt (fix round 2).** The verifier saw Windows 11 Notepad show its access-key badges (key
tips) after a Ctrl+Win+Alt hotkey when Alt was released first. What was measured on the VM
(`test/keytip.ahk`, separate key events at `SendLevel 1`, release orders `awc acw wac wca cwa caw`):

- In a clean session the hotkey shows no key tips in any order, with or without anything in the library:
  a keyboard-like sequence (Ctrl, Win, Alt down; key; releases) keeps Notepad seeing Ctrl held.
- The test driver `snap-keys.ahk`, which sends `SendEvent "^#!x"` 28 times at `main.ahk`, leaves Windows
  in a state where Notepad shows key tips whenever Alt is released before Ctrl, even for a bare Ctrl,
  Win, Alt press with no hotkey and with no AutoHotkey process running, and even in a newly started
  Notepad. Then 3 of 6 orders showed the badges (4,838 to 5,252 changed pixels in the toolbar band).
  28 hotkeys sent as separate key events in 4 release orders did not cause it. The verifier's sweep
  sends hotkeys the same way, which is how it got there; whether a real keyboard can get there is not
  known (none was tested).
- In that state an unassigned key event (`vkE8`, `vkFF`, `vk07`), F24 or a repeated Alt down between Alt
  down and Alt up did not stop the badges; a Ctrl key event pair (`LCtrl` up then down while Ctrl is
  held) did, and it also cleared the state.

So step 0 of section 4 sends, while Alt is held, one Ctrl key event pair (first built with `keybd_event`): if a Ctrl
is held, its up and then its down, so it ends held exactly as the user holds it; otherwise a down then
up. `keybd_event` rather than `Send`, because AutoHotkey's `Send` adjusts what it sends by its own
modifier and hook state. Measured after the change: 0 badges in all 6 orders, also starting from the bad
state; the bare sequence afterwards clean; Left then Right under one held Ctrl+Win+Alt both snapped;
all 28 hotkeys at 1280 x 800 and 1920 x 1080 150% still put the window on its cell with the window still
active (no Start menu). Before (library without it, after `snap-keys.ahk`): 3 of 3 Alt-first orders with
badges, and the bad state left behind. AutoHotkey has its own mask for Alt and Win releases
(`A_MenuMaskKey`, `vk11sc01D` in v2.0.30), but `hook.cpp` skips Alt while Ctrl is held ("No need to
mask if Ctrl is down"), and v2.0.30 sends it as the generic `VK_CONTROL`. It lives in `Snap.ToCell`,
so hand-written hotkeys get it as well; a snap called while Alt is up sends nothing.

Fix round 1 of section 19: the pair now goes out in one `SendInput` call (the same events), and a
multi-window layout sends it once per press instead of once per window (`Snap._maskOff`). With two
`keybd_event` calls and six windows a layout sent six Ctrl up / Ctrl down pairs; the layout key pressed
again while they went out once landed between an up and its down (the VM busy laying out six apps), so
Ctrl looked released, `main.ahk` let the key through and Windows took Win+Alt+6 for "the sixth taskbar
button's jump list" (Notepad's, on the VM). Events of one `SendInput` call are never interleaved with
other input.

**The race the Ctrl pair can lose (fix round 3).** The round-3 verifier saw the badges once more, on the
first hotkey after the test windows were reopened and `main.ahk` restarted at 1360 x 768. Reproduced on an
exclusive desktop (`winvm lock`) with `test/keytip-first.sh`, which repeats exactly that sequence and
sends the chord the verifier's way (one `SendEvent "^#!{Left}"` at `SendLevel 1`, no key delay): 3 of 60
tries (tries 4, 56 and 57), each with 4,800 badge pixels; with an extra logging keyboard hook running
(`test/keylog.ahk`), 0 of 30. Cause, from those logs and `test/keytip-race.ahk`: the sender's events go
Win down, Alt down, Ctrl down, Left down and up, Win up, Alt up, Ctrl up, the Alt release 1.9 to 11.9 ms after
Left down; the hotkey runs on `main.ahk`'s main thread, which the keyboard hook only posts to, and the
library's Ctrl pair went out 0.2 to 3.3 ms after Left down (30 of 30 before the Alt release, closest by
1.1 ms). When the pair comes after the release, `_MaskMenu` finds Alt up and sends nothing, and Notepad
shows the badges: with the snap held back 20 ms in front of the library, 40 of 40 presses showed them
(16 of them with the hold-back hotkey tried below, which never fired); with no delay, 0 of 24
(`test/artifacts/fix-round-3/keytip-race.log`). The first press after a restart is the slowest, which is why it was the one seen;
the logging hook slows the sender enough to hide it. Not fixed, because no stock-AutoHotkey fix was
found: holding back the Alt release with a suppressing `*^LAlt up` hotkey and sending it again after the
snap (tried) never fires for an AutoHotkey sender, whose modifier releases carry AutoHotkey's "ignore
except for modifier state" marker; a script-level low-level hook would run on the same main thread that
is busy snapping, stalling the keyboard; passing the key through (`~`) would hand Ctrl+Win+Alt+Left to
Windows and the app. Only a chord sent in one burst by a program can lose the race; a person releases
keys tens of milliseconds apart (not measured with a real keyboard).

**A Ctrl left down by the pair (December 2026).** Dan's QMK keyboard sends a snap chord as a tap: modifiers
down, key down, key up, modifiers up, each about a millisecond apart. When its Ctrl release arrived between
`_MaskMenu`'s look at Ctrl and the pair (Ctrl up, Ctrl down), the pair's down came last and Ctrl stayed down
until it was pressed again. `test/chord-tap.ahk` showed it in 13 of 81 taps with 0.1 to 0.3 ms between the
reports, and always Ctrl alone. So a chord of `keyboard-keys.ahk` that finds Ctrl held now sends no pair
(`Snap._tapped`). Tapping the other Ctrl key instead was tried and dropped: its release makes Windows count
the held Ctrl as up for hotkeys, so a held Ctrl+Shift+Alt+F18 went on as Shift+Alt+F18. The keys of
`hotkeys.ahk`, which fingers press, keep the pair.

Why Ctrl+Win+Alt: Windows owns Win+Arrow (snap), Win+Shift+Arrow (move to monitor), Win+Ctrl+Arrow
(virtual desktops) and Win+Alt+Arrow (snap up/down); Ctrl+Alt+Arrow and Ctrl+Alt+letter are used by
editors (VS Code adds cursors with Ctrl+Alt+Up/Down) and Ctrl+Alt is AltGr on many layouts. The three
keys sit side by side at the bottom left, so the left hand holds them and the right hand picks the cell.
The letters for quarters and column thirds are the ones the macOS tool Rectangle uses. No row adds
Shift, on purpose: Ctrl+Win+Alt+Shift is the Office key.

Measured on the VM: all 25 keys fired, each put the window on the right cell, the window stayed
active, and nothing else reacted (no Start menu, no desktop switch).

Elevated windows: a non-elevated script cannot move the windows of elevated programs (Task Manager,
an admin terminal). The stock installer ships `AutoHotkey64_UIA.exe` for this (it is on the VM).
`main.ahk` carries one switch, `UseUiAccess := false`; when true and the script is not already running
under a `_UIA.exe`, it restarts itself with `Run '*UIAccess "' A_ScriptFullPath '"'` and exits.
Off by default because it could not be tested on the VM.

## 10. File layout

```
ahk-gordon/
  main.ahk              entry script: #Requires AutoHotkey v2.0, #SingleInstance Force, UseUiAccess,
                        #Include lib\snap.ahk, #Include hotkeys.ahk. Later features add one include each.
  hotkeys.ahk           every key binding and setting of the repo, one section per feature
  lib/
    win32.ahk           rectangles and Win32 wrappers with no snapping policy: RectOf, FrameOf, InsetsOf,
                        MonitorInfo, Placement get/set, DWM get/set, QPC, InPhysicalPixels(fn). Reusable.
    snap.ahk            #Include win32.ahk; class Snap (settings, ToCell, tracking, hook, re-check) and
                        the global Snap* wrappers and SnapBindHotkeys
    snap-split.ahk      the multi-window layouts, class SnapSplit and SnapSplit* (section 19)
  scripts/windows/
    snap-picker.ahk     the layout picker (picker-design.md)
    snap-save.ahk       saved arrangements (layouts-save-design.md)
  test/
    README.md           how to run everything (exists; extend)
    vm.sh               host helper: sync, run, screenshot (exists). Add: sync main.ahk, hotkeys.ahk and
                        lib\ to C:\ahk-gordon, and a `main` command that starts main.ahk there, detached
    lib/winprobe.ahk    measurement helpers: backdrop, screen grab, JSON output (exists)
    apps.ahk, display.ahk, backdrop.ahk, gapcheck.py     (exist)
    appbar.ahk          resident docked bar: `appbar.ahk left 61 top 41`; gives odd or shifted work areas
    late.ahk            test window that widens itself by 10 px, once per launch, 60 ms after its first resize
    stall.ahk           resident test window whose thread stops answering for 9 s
    snap-test.ahk       the harness: runs numbered scenarios against lib\snap.ahk (section 11)
    snap-keys.ahk       presses the real hotkeys at a running main.ahk and times them from outside
    split-keys.ahk      the multi-window layouts through the real Ctrl+Win+Alt+1..6 (section 19)
    keytip.ahk          (fix round 2) Notepad's key tips after a hotkey, every modifier release order
    virtprobe.ahk       (fix round 2) a window's pixels against its DWM frame; holemap.py maps its output
    run-all.sh          host side: every display, every scenario, artifacts; exit 1 on any failure
    stopmain.ahk        ends a running main.ahk the normal way (its OnExit restores corners)
    proto.ahk           the design-stage prototype; delete once snap-test.ahk covers its experiments
    artifacts/          screenshots and bulky output (git-ignored)
  docs/
    design.md           this file
    research/           borders.md, vm-probe.md, vm-setup.md, data/
```

Notes for the builder, each one measured: a relative `#Include` resolves against the including file,
so `lib\snap.ahk` can say `#Include win32.ahk`. Test scripts need `#SingleInstance Off` (a second
launch of the same file otherwise opens a "replace instance?" dialog and hangs `winvm gui`). AutoHotkey
names are case-insensitive, so a variable `d` overwrites a variable `D` and a variable `log` collides
with the function `Log`. A script sending keys to another script's hotkeys must set `SendLevel 1`:
`^#!Left` did not fire at level 0.

## 11. Test plan

Everything runs on the VM through `test/vm.sh run snap-test.ahk <id>` unless marked manual.
`snap-test.ahk` includes `..\lib\snap.ahk`, finds its windows through the registry written by
`apps.ahk`, prints one JSON line per snap and one summary line per scenario, and exits 1 if any
criterion fails.

### How things are measured

- **Frame error**: `DwmGetWindowAttribute(hwnd, 9)` against the cell, per side, in pixels.
- **Gap, corner and overlap pixels**: the two-backdrop method of `test/README.md`: screen grabbed over
  a magenta and then a green backdrop; a pixel is desktop only if it is a magenta shade in the first
  and a green shade in the second. Desktop pixels within 10 px of a cell corner are corner pixels,
  elsewhere gap pixels. Overlap pixels are computed from the frames.
- **Time, in the harness**: `QueryPerformanceCounter` around each library call. Any snap of 400 ms or
  more fails the scenario. Each run prints median and worst per app kind.
- **Time, independent**: `snap-keys.ahk` is a separate process. It notes the time, sends the hotkey
  (`SendLevel 1`) to the running `main.ahk`, and polls the DWM frame until it equals the cell. It
  shares no code path with the library's own `ms`.
- **Time, on screen**: for snaps that leave a state, the sampler from `proto.ahk` (`EdgesOnScreen`):
  one screen grab per sample, about every 16 ms, checking that 12 backdrop pixels lie outside each
  edge and a window pixel on it. The time of the first sample from which all four edges stay correct
  must be under 400 ms.

### Displays

| Id | Display | Work area | Why |
| --- | --- | --- | --- |
| D1 | 1280x800, 100% | 1280x752 | width not divisible by 3, height not by 3 |
| D2 | 1360x768, 100% | 1360x720 | width mod 3 = 1 |
| D3 | 1920x1080, 125% | 1920x1020 | insets 8, corner radius larger |
| D4 | 1920x1080, 150% | 1920x1008 | insets 9, border 2 px |
| D5 | 1280x800, 100%, `appbar.ahk left 61 top 41` | 1219x711 at 61,41 | odd width and height, shifted origin |

After a scale change close and reopen the test windows, except in scenario 22.

### App mixes

| Id | Kinds, in cell order | Why |
| --- | --- | --- |
| M1 | notepad, explorer, conhost, vscode, win32, regedit | six different frame kinds that fit a sixth at D1 |
| M2 | edge, terminal, calc, notepad, explorer, regedit | three kinds with minimum sizes larger than a sixth at D1 |
| M3 | regedit, gui-resize, gui-nocaption-resize, gui-pmv2, conhost, notepad | classic, caption-less (6 px insets) and Notepad (5 px) side by side |
| M4 | edge, terminal, vscode, explorer | Chromium, Terminal, Electron: fit halves and quarters at every display (builder's addition) |

The builder widened the tiling scenarios beyond these mixes (every step's kinds are in
`test/snap-test.ahk`): halves also with edge + terminal and vscode + calc, thirds also with calc,
two-thirds also with edge and terminal, quarters also with M4, row thirds also with edge + terminal.

A layout with fewer cells uses the first kinds of the mix.

### Scenarios

| # | What | Display | Trigger | Pass criterion |
| --- | --- | --- | --- | --- |
| 1 | Cell arithmetic, no windows: every grid of section 2 on work areas 1280x752, 1360x720, 1219x711, 1920x1008, 2560x1392, 3440x1400 and 1001x999 at origins (0,0), (61,41), (-1920,0) | any | `snap-test.ahk 1` | first edge = start and last edge = end exactly; edges strictly increasing; cell sizes within one grid differ by at most 1 px; neighbour cells share the identical edge; half edge = quarter edge; third edges = sixth column edges; two-thirds = the union of two thirds |
| 2 | Each of the 28 helpers on `regedit`, direct call | D1 | `snap-test.ahk 2` | frame error `0/0/0/0`, status `exact`, under 400 ms, 28 of 28 |
| 3 | Each of the 28 default hotkeys on `explorer` through a running `main.ahk` | D1 | `test/vm.sh main` (starts `main.ahk` on the VM), then `test/vm.sh run snap-keys.ahk explorer` | frame error `0/0/0/0` and frame on cell under 400 ms after the key was sent, 28 of 28; the window is still the active window after each key |
| 4 | Left half + right half, mix M1 | D1 to D5 | `snap-test.ahk 4` | per window error `0/0/0/0`; gap 0, corner 0, overlap 0 pixels; each snap under 400 ms |
| 5 | Three column thirds, M1 | D1 to D5 | `snap-test.ahk 5` | same as 4 |
| 6 | Left two-thirds + right third, then left third + right two-thirds, M1 | D1, D5 | `snap-test.ahk 6` | same as 4 |
| 7 | Four quarters, M1 and M3 | D1 to D5 | `snap-test.ahk 7` | same as 4 |
| 8 | Six sixths (3 x 2), M1 and M3 | D1 to D5 | `snap-test.ahk 8` | same as 4 |
| 9 | Three row thirds: regedit, conhost, notepad; then top two-thirds + bottom third | D1, D4, D5 | `snap-test.ahk 9` | same as 4 |
| 10 | Mixed grids: left half (explorer) + top-right quarter (notepad) + bottom-right quarter (regedit); then left third + centre third + top-right sixth + bottom-right sixth | D1, D5 | `snap-test.ahk 10` | same as 4 |
| 11 | Control: scenario 8 with plain `WinMove` to the cell | D1 | `snap-test.ahk 11` | more than 10,000 gap pixels. If not, the gap test itself is broken |
| 12 | Scenario 8 with `Snap.SquareCorners := false` | D1 | `snap-test.ahk 12` | error `0/0/0/0`, gap 0, overlap 0; corner pixels greater than 0 (the probe measured 326 at D1) |
| 13 | Every kind of `apps.ahk open all`, floating, to left half, right two-thirds and bottom-right quarter | D1, D4 | `snap-test.ahk 13` | status as in the table below; `exact` rows have error `0/0/0/0`; other rows meet their guarantee from section 5; the frame is unchanged 500 ms later; under 400 ms |
| 14 | Start states maximized, minimized, minimized-from-maximized, arranged (Win+Left), each then snapped, alternating left half and right half, and once more to the centre cell `SnapToCell(8, 8, 2, 2, 6, 6)` for the on-screen check (all four edges have backdrop outside): notepad, explorer, edge, terminal, vscode, calc, regedit, gui-resize, gui-tool-resize | D1, D4, D5 | `snap-test.ahk 14` | error `0/0/0/0`; afterwards `IsZoomed` = 0, `IsIconic` = 0, `IsWindowArranged` = 0; API time under 400 ms; on-screen time to the centre cell under 400 ms |
| 15 | Minimum sizes: six sixths with M2 | D1 | `snap-test.ahk 15` | edge, terminal, calc report `size-limit`; their anchored edges have error 0 (anchor rule of section 5, written out in the harness); no frame crosses the work-area edge; gap pixels 0; the other three windows `exact` |
| 16 | Scenario 15 with `Snap.ForceSize := true` | D1 | `snap-test.ahk 16` | all six error `0/0/0/0`, `forced` true on the three, gap 0, overlap 0 |
| 17 | Fixed-size windows: charmap and gui-fixed to right half, bottom-right quarter, centre third | D1 | `snap-test.ahk 17` | status `fixed-size`; frame width and height unchanged; right and top edge error 0 in the right half; right and bottom 0 in the bottom-right quarter; left and top 0 in the centre third |
| 18 | Refusals: the desktop active, the taskbar active, Start menu open, Task View open, `gui-borderless`, a hidden window, a handle that no longer exists | D1 | `snap-test.ahk 18` | `refused` with reasons `shell`, `shell`, `no-frame`, `no-frame`, `no-frame`, `hidden`, `no-window`; no top-level window's frame changed; each call under 50 ms |
| 19 | Stalled window: `stall.ahk`, snapped 2 s into its stall | D1 | `snap-test.ahk 19` | `refused` / `busy`; the call returns in under 300 ms; the window's frame is unchanged |
| 20 | Late mover: a fresh `late.ahk` to left half | D1 | `snap-test.ahk 20` | the frame is 10 px too wide at some point within 100 ms of the call (the test window really moved late); 300 ms after the call the frame error is `0/0/0/0`; `Snap.Last.late` is true; `ms` under 400 |
| 21 | Un-snap: snap notepad, vscode, regedit; read attribute 33; drag each 100 px with the mouse, grabbing the title bar 260 px left of the right edge and 14 px below the top (worked for regedit, Notepad and a Gui; not tried on VS Code); then snap all three again and let the script exit | D1 | `snap-test.ahk 21`, then `snap-test.ahk 21b` (reads the attribute after 21 has exited) | attribute 33 reads 1 after the snap; within 500 ms of the drag it reads the pre-snap value (0; 2 for vscode); in 21b every window reads its pre-snap value |
| 22 | Virtualized windows: with gui-resize, gui-unaware, win32, gui-nocaption-resize and ahk-main open at 100%, switch to D4 without reopening; each to left half, centre third, bottom-right sixth, top-left quarter, right third, bottom half | D4 | `snap-test.ahk 22` | inner edges never short (error 0 to +2); work-area edges never over (error 0 or -1); no desktop pixel in the 5 px inside each edge of the frame, over magenta and green (`EdgeHoles`, added in fix round 2); at most 16 moves; under 400 ms; status `exact` or `approx` |
| 23 | Tiling with a virtualized window: 2 x 2 of gui-unaware, regedit, notepad, gui-resize (opened fresh) | D3, D4 | `snap-test.ahk 23` | gap pixels 0; frame errors within the limits of 22 |
| 33 | A bitmap-stretched window tiled with other apps, the verifier's round-2 layouts (fix round 2): gui-unaware as left, centre and right third, top-left and bottom-centre sixth, left fourth, centre half and right fourth, left and right half, top-left quarter, top row third, left two-thirds, next to explorer, regedit, notepad, conhost, win32 | D3, D4 | `snap-test.ahk 33` | every status meets section 5; gap pixels 0; corner pixels 0 unless a window reports `corners: "round:line"`; frames unchanged after the snap |
| 33c | Control for 33: the line rule switched off in the library (the code before fix round 2), three thirds layouts | D4 | `snap-test.ahk 33c` | more than 0 gap pixels, or the gap test cannot see the line |
| 35 | Bitmap-shrunk windows tiled with other apps (fix round 3): gui-resize, win32, gui-nocaption-resize, gui-tool-resize opened at 150% (D3) or 125% (D2), then the scale lowered to 125% / 100% without reopening; 8 layouts: the verifier's sixths, thirds, halves and quarters next to notepad, explorer, regedit, plus the caption-less Gui at the left monitor edge, a centre third, row thirds and 25/50/25; then gui-resize and win32 from maximized, minimized, minimized-from-maximized and arranged | D3, D2 (prepared by run-all.sh) | `snap-test.ahk 35c,35` | gap pixels 0 and corner pixels 0 over the whole work area (monitor edges included); no desktop in the 5 px inside each shrunk window's visible frame; every status `exact` or `approx` and within section 5 (the harness writes out the shrunk rule and the off-screen test itself); frames unchanged after the snap; no state left behind |
| 35c | Control for 35: the shrunk model switched off in the library (the code before fix round 3), sixths and thirds | D3, D2 | `snap-test.ahk 35c` | more than 0 gap pixels, or the gap test cannot see the shrunk windows' lines |
| 34 | Notepad's key tips (fix round 2): Ctrl+Win+Alt+Left at a running `main.ahk` as separate key events, modifiers released in all 6 orders; then Left and Right under one held Ctrl+Win+Alt; then the bare Ctrl, Win, Alt press with Alt released first and no key (run right after `snap-keys.ahk`, which used to leave the state of section 9 behind) | D1, D4 | `test/vm.sh main`, then `test/vm.sh run keytip.ahk` | 0 changed pixels in Notepad's toolbar band 600 ms after the second press of each order and after the bare press; both held-modifier presses snap |
| 24 | Shifted work area and state changes: app bar on top 40 px, then on the left 60 px; notepad, explorer, gui-resize, gui-tool-resize from floating, maximized, arranged, minimized | D1 | `snap-test.ahk 24` | error `0/0/0/0`, 32 of 32 |
| 25 | Timing sweep: every kind of `apps.ahk open all`, 30 snaps each, cycling through the 28 helpers | D1, D4 | `snap-test.ahk 25` | no snap of 400 ms or more; the run prints median and worst per kind |
| 26 | Independent timing: `snap-keys.ahk` on notepad, explorer, edge, taskmgr, 28 keys each | D1, D4 | `test/vm.sh main`, then `test/vm.sh run snap-keys.ahk notepad explorer edge taskmgr` | frame on cell (or on the expected `size-limit` frame) under 400 ms after every key |
| 27 | Mixed DPI, manual on a PC with two monitors at different scales: `SnapToCell(2, 1, 1, 1, 1, 1, "A", 2)` on notepad, explorer and a browser, both directions | Dan's PC | run the line from a test hotkey | `Snap.Last.err` is `0/0/0/0` and `Snap.Last.ms` is under 400 |
| 29 | Centre half: left fourth + centre half + right fourth, four triples (regedit edge explorer; conhost vscode gui-resize; gui-nocaption-resize notepad gui-pmv2; explorer terminal regedit) | D1 to D5 | `snap-test.ahk 29` | same as 4 |
| 30 | Scenario 8 with `Snap.BorderColor := 0x757575` | D1 | `snap-test.ahk 30` | same as 4, and the two seam pixels of every shared edge read the same over magenta and green (opaque window pixels) |
| 31 | Oversized windows in cells that touch neither work-area edge of an axis (added in fix round 1): calc, paint, edge, terminal, taskmgr, gui-minmax, charmap, gui-fixed, each from floating to middle row third, centre third, centre half, top-centre sixth, bottom-centre sixth, the centre of 3 x 3, `SnapToCell(1, 3, 1, 2)` and columns / rows 2-3 of 4 x 4 (helpers where one exists); then regedit / calc / notepad and regedit / paint as top, middle, bottom row third, measured on screen | D1 to D5 | `snap-test.ahk 31` | every status meets section 5 with the anchor written out in the harness (including the pull back inside the far work-area edge); no frame that fits the work area crosses any work-area edge; frame unchanged 150 ms later; gap pixels 0; under 400 ms |
| 32 | The `approx` promise is checked, not assumed (added in fix round 1): gui-resize, gui-unaware, win32, gui-nocaption-resize opened at 100%, switched to D4; steps 9 and 10 of the library run with the clock already past 250 ms, so the virtualized search gets one try; 8 cells each | D4 | `snap-test.ahk 32` (with 22) | the status is `exact` when the frame is the cell, `approx` when the harness's own check of the promise holds, `inexact` otherwise; `size-limit` rows are skipped |
| 28 | Elevated window, manual on a PC with UAC on: snap Task Manager with the script not elevated, then with `UseUiAccess := true` | Dan's PC | the left-half hotkey | first: tooltip names access denied, the window does not move; second: error `0/0/0/0` |

Expected status for scenario 13 at D1 (cells 640 x 752, 854 x 752, 640 x 376):

| Kind | Left half | Right two-thirds | Bottom-right quarter |
| --- | --- | --- | --- |
| win32, regedit, notepad, explorer, conhost, terminal, edge, vscode, settings, taskmgr, gui-resize, gui-tool-resize, gui-nocaption-resize, gui-ontop, gui-pmv2, gui-unaware, ahk-main | `exact` | `exact` | `exact` |
| calc (minimum height 502) | `exact` | `exact` | `size-limit`, error `0/126/0/0` |
| paint (minimum 690 x 493) | `size-limit`, `0/0/50/0` | `exact` | `size-limit`, `50/117/0/0` |
| gui-minmax (maximum 902 x 632) | `size-limit`, `0/0/0/-120` | `size-limit`, `0/0/0/-120` | `exact` |
| charmap, gui-fixed, gui-tool | `fixed-size` | `fixed-size` | `fixed-size` |
| gui-borderless, gui-nocaption-border | `refused` / `no-frame` | same | same |

At D4 the minimum sizes are larger (vm-probe.md section 4); the harness computes the expected status
from the measured minimum instead of a fixed table.

Not covered by any scenario and stated as such in the README: Windows 10, Chrome, Firefox, Office, Qt
and Java apps, dark theme, an auto-hide taskbar, scales above 150%.

## 12. Fork verdict

**No fork.** Every call the design uses is an exported Win32 function reached through `DllCall` from
stock v2.0.30, and the prototype built that way already meets both bars on the VM: exact frames and a
worst case of 84 ms. A fork could only move this code from script to C++ or change what `WinMove` and
`WinGetPos` mean, and the second would silently shift every existing script that corrects for the 7 px
itself, everything positioned relative to a window's rect (`CoordMode "Window"` for mouse, pixel,
caret and tooltip coordinates), `Gui.Move` / `Gui.GetPos` / `Gui.Show`, and, if the interpreter were
made per-monitor DPI aware, `A_ScreenDPI`, Gui scaling and the size of every existing Gui; the UI
Access executables would also need re-signing on every upstream release. The one thing no build of
AutoHotkey can do is make another app accept a size below its own minimum without `SWP_NOSENDCHANGING`,
and that flag is available from script.

Fix round 2 found two more places where a fork came up, and neither needs one. The see-through line
of section 8 is drawn by the DWM for another process's window; no build of AutoHotkey can change that,
and the script avoids it by choosing sizes or leaving corners round. The Notepad key tips (section 9)
are fixed from script with one Ctrl key event pair per snap; AutoHotkey's own menu masking skips Alt
while Ctrl is held, and changing that in `hook.cpp` would add key events to every Ctrl+Alt hotkey of
every script.

## 13. Not in this version

Cycling sizes on repeated presses, an undo to the pre-snap rectangle, moving a window to the next
monitor, resizing neighbours, re-snapping after a display change, per-app rules. The API leaves room for
all of them (`monitor` argument, the tracked-window map).

Multi-window layouts (one key fills the screen with the last few windows) now exist too: section 19.

The on-screen grid picker that was listed here now exists: **Ctrl+Win+Alt+Space** opens the layout picker,
`scripts/windows/snap-picker.ahk`, specified in [`picker-design.md`](picker-design.md). It adds three things to this
library: `Snap.GroupRows` / `Snap.Groups` (which layout families the picker shows as their own tiles and
which as a grid that opens on a second click), and `Snap.Resolve`, a hook in step 3 of `_Place` that lets a
snap key pressed while the picker's panel is the active window snap the picker's target instead. Its tests:
`test/picker-test.ahk` (model, geometry, every screen pixel for pixel) and `test/picker-keys.ahk` (the real
hotkey, mouse and keyboard through `main.ahk`), both run by `test/run-all.sh`.

## 14. What the design stage measured

Raw output: `docs/research/data/*-proto-*.jsonl`. Reproduce with `test/vm.sh run proto.ahk <mode>`
after `test/vm.sh run apps.ahk open all`.

| Question | Result | File |
| --- | --- | --- |
| Is a DllCall-only snap exact and fast from every start state? | 200 snaps at 100%, 25 kinds x (4 floating cells, maximized, arranged, minimized, minimized-from-maximized): 135 `exact` with error 0; 25 size limits and 40 fixed-size, all anchored as specified; median 6.7 ms, worst 81.8 ms (Task Manager); frame final at return 200 of 200; 0 late changes in 500 ms; never left arranged, maximized or minimized; active window never changed | `100pct-proto-time.jsonl` |
| Same at 150% (1920x1080, scale changed live) | 72 snaps, 9 kinds: 48 `exact`, 24 size limits; median 14.8 ms, worst 84.1 ms | `150pct-live-proto-time.jsonl` |
| When are the pixels on the cell? | floating and arranged: by the first sample, 34 to 72 ms. Maximized: 340 to 370 ms with Windows' animation, 54 to 118 ms with attribute 3 set. Minimized: 248 to 273 ms, or 40 to 132 ms. 8 apps | `100pct-proto-screen.jsonl` |
| Does `SWP_NOSENDCHANGING` beat minimum sizes? | yes, 11 of 11 kinds took 300 x 200 and kept it for 800 ms; content breaks (`test/artifacts/force-strip.png`) | `100pct-proto-force.jsonl` |
| Work area shifted by a docked bar, placement coordinates | top and left bar: 32 of 32 exact, arranged windows in 0 extra moves | `100pct-proto-appbar.jsonl` |
| Odd work area 1219 x 711 | 2 x 2 and 3 x 2: error 0, gap 0, corner 0, overlap 0 | `100pct-proto-odd.jsonl` |
| Move/size WinEvent hook from a script | START and END arrive for a mouse drag of regedit, Notepad and a Gui; Win+Right raises neither and leaves attribute 33 at 1 | `100pct-proto-hook.jsonl` |
| Eligibility rules | 206 top-level windows: desktop, taskbar, Start menu, Task View refused; all app kinds pass | `100pct-proto-elig.jsonl` |
| Default hotkeys | 25 of 25 fired on two windows; frame on cell 4 ms median, 11.9 ms worst after the key, timed from a second process; library-internal 13 ms median, 42 ms worst | `100pct-proto-hotkeys.jsonl` |
| Virtualized windows at 150% | 40 snaps: 24 exact, 16 one pixel off on one edge in the allowed direction, at most 10 calls | `150pct-live-proto-virt.jsonl` |
| Stalled window | probe returns 0 after 203 ms (error 1460); `IsHungAppWindow` 0; an async `SetWindowPos` returns at once and does not move the window | not saved; one run, numbers in section 4 |

Not measured by anyone so far: more than one monitor and mixed DPI; a non-elevated script against
elevated windows, and UI Access; an auto-hide taskbar; Windows 10; Chrome, Firefox, Office, Qt, Java;
dark theme and accent borders; the cost of the corner and border calls on their own; whether an app
re-applies its own corner preference later; the early-stop rule of the virtualized search (the
prototype always tried all nine candidates); the deferred re-check and the tooltip (not in the
prototype).

## 15. What the build stage measured

`test/run-all.sh` on 2026-11-11 with the finished `lib/snap.ahk`, all five displays (D1 to D5),
exit code 0. Raw output and screenshots: `test/artifacts/run-20261111-183230/` (git-ignored).

| Question | Result |
| --- | --- |
| Tiling layouts with 0 gap, 0 corner and 0 overlap pixels and every shared and work-area edge at 0 px | 126 measured layouts; every one with all windows `exact` is 0 / 0 / 0 (scenarios 4-10, 29, 30, 12 at D1, D2, D5, D4, D3 as planned). The only non-zero layouts are the gap-test control (11: 44,628 gap pixels), the size-limit policy case (15: 97,042 overlap pixels from Edge, Terminal and Calculator, 0 gap) and one DPI-virtualized window at 150% (23: 1 px overlap, 504 pixels) |
| Time per snap through the library (harness QPC around the call) | 2,185 snaps, median 6.5 ms, worst 121.3 ms (Notepad from maximized at D5); per kind worst: Notepad 121, Explorer 100, Registry Editor 82, Calculator 78, Task Manager 71; none at 400 ms |
| Time from the real hotkey to frame on cell, timed by a second process | D1: 140 presses, worst 53.4 ms (Task Manager); D4: 112 presses, worst 69.3 ms (Task Manager); every window still active |
| Pixels on screen at the cell after leaving maximized / minimized / arranged | 108 samples, worst 229.5 ms (Calculator from maximized at 150%) |
| Deferred re-check | `late.ahk` widened itself 80 ms after the snap; corrected, `ms` 114.3 including the correction, `late` true |
| DPI-virtualized windows at 150% | 30 snaps of 5 kinds: 15 exact, 15 `approx` with one edge 1 px over an inner edge or 1 px short of a work-area edge; at most 6 moves |
| Minimized tool window | came back inactive and behind other windows until step 8.4 was added; then active and on screen within 87 ms |

One outlier not reproduced: in the first full run, Calculator restored from minimized-from-maximized
at D5 reached the screen at 625 ms (its API call returned at 31 ms; the first screen grab of the
sampler returned only at 625 ms, so either the DWM presented nothing for 0.6 s or the harness was
descheduled). 16 repeats of that case afterwards: worst 155 ms. The sampler now logs when its first
grab started and ended to tell the two apart next time.

## 16. Fix round 1

The verifier found one defect: a window whose minimum height is larger than the middle row third
(Calculator, Paint) was anchored at the cell top and ran past the bottom of the work area, under the
taskbar (Calculator at 1920 x 1080 150%: frame bottom 1086 against 1008). Root cause: the anchor rule
clamped only the left and top edge (`Max(x, work.l)`), so in a cell that touches neither work-area edge
of an axis nothing kept the far edge inside. The same code path placed fixed-size windows, so Character
Map and any fixed dialog spilled the same way (33 px at 1360 x 768). Fix: the `Min(x, work.r - fw)`
line of section 5. The harness had passed it because its anchor checks (`CheckGuarantee` in
snap-test.ahk, `Anchored` in snap-keys.ahk) also tested only the left and top edges, and no scenario put
an oversized window in a middle cell; both checks now write out the full rule and test all four
work-area edges, and scenario 31 covers the middle cells. Reproduced first at 1360 x 768 with the old
code (30 failures in scenario 31: Calculator 22 px, Paint 13 px, Character Map and gui-fixed 33 px past
the bottom), then fixed.

The reviewer found that `approx` was set without checking its promise. Fix: `_ApproxHolds` checks the
final frame side by side, and a frame that misses gets the new status `inexact` (section 5).

`test/run-all.sh` on 2026-11-11 after the fix, all five displays: `test/artifacts/run-20261111-202548/`
(every display passed except one scenario at D1: 20, `late.ahk did not start`, a test-window start-up
flake that did not recur in 6 reruns (alone, after 18 and 19, and in the full D1 rerun); `late.ahk` now retries its registration
and scenario 20 says whether its window existed), then D1 again in full: `run-20261111-205555/`, all
passed.

| Question | Result |
| --- | --- |
| Oversized windows in middle cells (scenario 31) | 320 snaps (64 per display, 8 kinds x 8 cells): every frame inside the work area, anchored per section 5; 56 of them pulled back from the far edge (10 at D1, 16 at D2, 4 at D3, 10 at D4, 16 at D5); the two row-thirds layouts per display: 0 gap pixels |
| The verifier's case through the real hotkey (Ctrl+Win+Alt+H at `main.ahk`) | Calculator 1360 x 768: frame `0,218` to `1360,720`; Paint `0,227` to `1360,720`; 1920 x 1080 150%: Calculator `0,258` to `1920,1008`, Paint `0,267` to `1920,1008`; bottom border pixel on row 719 / 1007, taskbar from the next row; screenshots `test/artifacts/fix-round-1/` |
| `approx` promise (scenario 32, one search try on purpose) | 31 snaps at 150%: 14 `exact`, 5 `approx`, 12 `inexact` (1 px inner gap, or -1 / +2 px on a centre cell), each status equal to the harness's own check; scenario 22 with the normal budget: every snap within the promise |
| Tiling layouts with every window `exact` | 0 gap, 0 corner, 0 overlap pixels, every edge 0 px, at every display |
| Time per snap (harness QPC around the call) | 2,535 snaps, median 7.1 ms, worst 146.2 ms (Terminal from minimized-from-maximized at 150%); none at 400 ms |
| Time from the real hotkey to the final frame (second process) | 252 presses, worst 86.9 ms (Explorer at 150%); Calculator and Paint, 28 keys each at 1360 x 768: worst 39.1 ms |

## 17. Fix round 2

The verifier found two defects; the reviewer found none.

**A 1 px desktop column inside a bitmap-stretched window at 150%.** Reproduced first with the old code:
`snap-test.ahk 33c` (the library's new rule switched off) shows 951 gap pixels per thirds layout at
exactly the verifier's columns, x = 639, 1278 and 1918, while every DWM frame is on its cell. Root cause
(section 8): with `DWMWCP_DONOTROUND` the DWM draws a stretched window's border without covering the
whole stretched 1-logical-pixel border band; at 150% a 1 px transparent column remains inside the right
border whenever the window's logical width and height are both odd (441 x 679 for a third of 1920 x
1008). Found with `test/virtprobe.ahk` and `test/holemap.py` over 12 x 12 logical sizes at 125%, 150%,
175%, 200%, 225%, 250% and 300%; the same probe showed that at 250% and above every window, aware or
not, gets the line on all four sides with square corners, and that Windows' own Win+Left snap does too.
Fix: `_SquareLeavesLine` / `_StretchLine` decide per window and final size whether square corners would
leave the line; the virtualized search avoids such sizes where the table allows (150%, 175%, 225%);
corners stay round only where it cannot (`corners: "round:line"`). The harness was not wrong in what it
measured (its gap count catches the column, see 33c); it lacked a layout with this window in a third.
Scenario 33 adds the verifier's layouts at D3 and D4 and scenario 22 now reads the pixels inside every
edge (`EdgeHoles`).

**Notepad's key tips after a hotkey.** Reproduced: 3 of 6 release orders, 5,252 changed pixels. Root
cause and fix in section 9: synthetic `Send "^#!x"` hotkeys leave Windows in a state where a Ctrl+Win+Alt
press with Alt released first is a lone Alt tap to Notepad; the library now sends one Ctrl key event
pair while Alt is held, which both prevents the key tips and clears that state. A first attempt with an
unassigned key (`vkE8`) passed a fresh session and failed in the full run, which is how the state was
found; `keytip.ahk` now also checks the bare press after the hotkeys.

`test/run-all.sh`, all five displays, `test/artifacts/run-20261112-000608/`: every snap-test scenario
passed at every display (D1 24 + 21 + 21b, D2 9, D5 10, D4 2 + 13, D3 8), both `snap-keys` steps
passed; `keytip` failed at D1 and D4 with the `vkE8` mask (the finding above). After the Ctrl-pair fix
the hotkey steps were run again at D1 and D4 (`test/artifacts/run-20261112-011033-keys/`): scenario 3 at D1, 26
and `keytip` at D1 and D4, all passed. The snapping code did not change between the two runs.

| Question | Result |
| --- | --- |
| The verifier's layouts with the unaware window (scenario 33) | 13 layouts at D4 and 13 at D3: 0 gap, 0 corner pixels, every window square-cornered, every status within section 5 |
| Scenario 22 (five virtualized kinds, six cells, 150%) | 30 snaps: 3 `exact`, 27 `approx`, 0 desktop pixels inside any frame, none kept round |
| The verifier's thirds on screen, real screenshots (`test/artifacts/fix-round-2/d4-s33-step*-magenta.png`) | 0 desktop pixels in columns 637 to 641, 1277 to 1281 and 1917 to 1919 (and 477 to 481, 1437 to 1441 for the 25/50/25 layout), rows 60 to 990 |
| Time per snap (harness) | 2,630 snaps, median 6.7 ms, worst 145.1 ms (Terminal from maximized at D4); gui-unaware median 7.4 ms, worst 94.4 ms; none at 400 ms |
| Time from the real hotkey to the final frame (second process) | 252 presses at D1 and D4, median 7.7 ms, worst 96.9 ms (Task Manager at D4) |
| Line-aware search, unaware window at 150%, 13 cells | 1 to 16 moves, 3 to 85 ms |

Not measured: a real keyboard (all keys synthetic); Windows 10; stretch ratios other than 125% to 300%
in 25% steps (they count as "always", so such windows keep round corners); windows scaled down (window
DPI above the monitor's; measured in fix round 3, section 18); the line rule for aware windows at 250% and above inside the test plan (only
by hand with `virtprobe.ahk`, Registry Editor, Notepad and a per-monitor Gui at 3840 x 2160).


## 18. Fix round 3

The verifier found one defect and one sighting it could not explain; the reviewer found none.

**1 px desktop lines along bitmap-shrunk windows.** Font Viewer and AutoHotkey Guis opened at 150% with
the scale then lowered to 125% (or 125% to 100%) showed pure desktop columns and rows 1 px wide along
their left, right and bottom edges, while every DWM frame was on its cell or 1 px over, and the library
called them `size-limit` with a 1 px error. Reproduced first with the old code: scenario 35c (the model
switched off) counts 5,410 gap pixels in the verifier's sixths and 3,236 in its thirds at 1920 x 1080
125%, 2,993 and 2,962 at 1360 x 768 100%, the verifier's own numbers within a few pixels. Root cause:
for a window whose DPI is above its monitor's, Windows draws the border inside the scaled content, up to
1 px inside the DWM frame (section 5 has the measured rule), so the frame the library aimed was not the
picture the user sees; and those windows were not recognised as DPI-scaled (only stretched ones were), so a
1 px rounding near the monitor edge ended as `size-limit`. Fix: `_PaintedFrame` (the measured model,
applied in `_ReadFrame`, so every step aims, records and reports the painted frame), `_IsShrunk`, and
the pair search with the shrunk costs and `approx` rule of section 5. Found with `test/shrinkprobe.ahk`
and `test/dpimetrics.ahk`. The harness had never put a window in this state; scenario 35 now does, at
D3 and D2, and 35c shows the gap count sees the lines.

What remains for these windows: the DWM frame overlaps each neighbour's frame by 1 px (nothing shows);
the caption-less Gui at 144/120 cannot take every width when its rect crosses the monitor edge, so it ends
`approx` with 1 or 2 px off screen (24 of 28 layouts); a system-aware app that draws its own frame was not
available, so the "1 px inside the frame" fallback is untested; a real second monitor was not used.

**Notepad's key tips, seen once by the verifier.** Real, and a race; reproduced in 3 of 60 tries on an
exclusive desktop, cause measured, not fixed (section 9, "The race the Ctrl pair can lose").

`test/run-all.sh`, one display per `winvm lock`, 2026-11-12, every display passed:
`test/artifacts/run-20261112-052835` (D1), `-053855` (D2), `-054249` (D5), `-054707` (D4), `-055743` (D3).

| Question | Result |
| --- | --- |
| The verifier's layouts with shrunk windows (scenario 35, 8 layouts) | D3 (150% -> 125%) and D2 (125% -> 100%): 0 gap and 0 corner pixels in all 16 layouts; 68 snaps (34 per display: the tiled windows of every kind plus 8 from maximized, minimized and arranged), 62 `exact`, 6 `approx` (the caption-less Gui at the left monitor edge, 1 or 2 px off screen), at most 12 moves and 86.8 ms; the start states left nothing behind |
| Control with the model off (35c) | D3: 5,410 and 3,236 gap pixels; D2: 2,993 and 2,962 (sixths, thirds) |
| The verifier's pixels on screen, real screenshots | x = 0 and 1919, y = 509 and 1019, x = 638 to 640 at D3, the matching places at D2: each is now the window's own tinted border pixel (`B52FB5` over magenta, `2FB52F` over green), never backdrop (`test/artifacts/fix-round-3/after-fix-zoom.png`) |
| Everything else | all earlier scenarios pass at every display; 2,716 snaps through the harness, median 7.6 ms, worst call 209.7 ms (Calculator to the right half at D4, scenario 4; the library's own `ms` for it was 6.7, the rest went in the call's bookkeeping after the frame was final); hotkey to final frame from a second process, 252 presses at D1 and D4, worst 54.2 ms; `keytip.ahk` 0 key tips in all 6 orders at D1 and D4 |

## 19. Multi-window layouts

Added 2026-11-13 on Dan's request: "Layouts are predefined setups (for just a single monitor). One layout -
25% vert, 50% vert, 25% vert. There should be a shortcut that would allow me to just say, 'Take my last
three active windows and put them in this layout'. 1/3 vert, 1/3 vert, 1/3 vert. Top half and bottom half.
50/50 vert split. 4x way split. 6x way split. Shortcuts for each of these."

**Names.** Dan calls them layouts. In this library a layout is already one window's position
(`Snap.Layout`, `Snap.Layouts`, `SnapLayout`), so the multi-window kind is a **split** in the code:
`lib/snap-split.ahk`, class `SnapSplit`, the table `SnapSplit.SplitRows`, the helpers `SnapSplit<Name>()`.
The README calls them layouts. No existing name changed.

| Key (Ctrl+Win+Alt +) | Split | Places, in fill order (rows of `Snap.Layouts`) | Helper |
| --- | --- | --- | --- |
| 1 | `TopBottom` | TopHalf, BottomHalf | `SnapSplitTopBottom` |
| 2 | `LeftRight` | LeftHalf, RightHalf | `SnapSplitLeftRight` |
| 3 | `ThreeColumns` | LeftThird, CenterThird, RightThird | `SnapSplitThreeColumns` |
| 4 | `FourWay` | TopLeftQuarter, TopRightQuarter, BottomLeftQuarter, BottomRightQuarter | `SnapSplitFourWay` |
| 5 | `WideCenter` | CenterHalf, LeftFourth, RightFourth (25 / 50 / 25, the middle first) | `SnapSplitWideCenter` |
| 6 | `SixWay` | the six sixths, top row left to right, then the bottom row | `SnapSplitSixWay` |

The digit is the number of windows; 5 is the one with the 50% in the middle (the suggested keys, kept).
Measured on the VM with `main.ahk` stopped: Ctrl+Win+Alt+1 to 6 do nothing in Windows 11 (no app starts,
no jump list, the focus stays), with Notepad or the taskbar focused. A place is a name of `Snap.Layouts`
or a cell `[cols, rows, col, row, colSpan, rowSpan]`, so a seventh split is one more row (plus a key and a
one-line helper).

### What a press does (`SnapSplit.Apply(name)`)

1. **The active window**: `GetForegroundWindow`, passed through `Snap.Resolve` (with the picker's panel
   open, that is the panel's target, and the panel closes as it does for a snap key, section 13). It counts
   as the window the user is in unless it is none, the desktop or the taskbar, hidden, a child, cloaked or a
   panel of this script (`_IsActive`); a frameless or no-activate window counts although no split takes it
   (fix round 1: before, only a window that passed the snap rule counted, so a frameless active window
   moved the target to the mouse pointer's monitor and was left out of the stacking).
2. **The monitor**: the active window's; the mouse pointer's when no window is active (the desktop).
3. **The windows**: `Recent(n + 4)`, the most recent windows for which `Snap.Eligibility(hwnd, true)` is
   empty (section 7: what Alt+Tab shows; minimized, tool, owned windows and the picker panel skipped) and
   `IsHungAppWindow` is false, most recent first (see *Recency* below). The first `n` are the chosen ones,
   the rest a reserve for a window that is refused in step 6. A window the previous press of the same key
   could not move is left out, so the same set is recognised in step 4; one refused as `busy` only while
   it still does not answer a 30 ms probe (verify round 2: it stayed out after it answered again, even as
   the active window). `SnapSplit.AnyMonitor` (default
   true) takes windows from any monitor and moves them all to the target monitor; false takes only
   windows already on it.
4. **The second press**: when the same split's previous press placed the same set of windows and every one
   of them still shows the frame that press left it with, every window moves on by one place, the last
   one to the first (for 25 / 50 / 25: middle to left, left to right, right to middle). Otherwise the
   recency order again. With fewer windows than places, they rotate through the filled places.
5. **In parallel first** (`Snap.Prestage`, fix round 1): a window answers a move only after it has laid
   itself out at the new size, so placing six windows one after the other costs the sum of six apps'
   layout times (six maximized windows at 150%: up to 501 ms, the round-1 defect). Prestage sends every
   chosen window the move `ToCell` would make first without waiting for it (`WPF_ASYNCWINDOWPLACEMENT` for a
   maximized or arranged window, `SWP_ASYNCWINDOWPOS` otherwise), so the apps lay themselves out side by
   side, and waits until each has carried its move out (no longer maximized and somewhere else; at most
   250 ms in all). A second round goes to the windows not yet on their cells (their insets change when
   they leave maximized). A window that came out larger than it was asked to be kept its own minimum
   size: the second round sends it where the anchor rule of section 5 puts it at that size (asking again
   for less would change nothing, and an unchanged window gives no sign that it is done), and `ToCell` is
   told of it when the refusal is clear (8 px or more; a window that has just left maximized can be a few
   pixels off for a moment: VS Code was 4 px, and the first version, which took that as a minimum, left
   VS Code 4 px too large). Windows that do not answer `WM_NULL` within 30 ms (hung or busy), minimized
   and fixed-size windows are left to `ToCell`: a move sent ahead to a hung window would be carried out
   whenever it answers again, after everything else. Prestage decides nothing and reports nothing.
6. **Placement**: each window through `Snap.ToCell` with the target monitor's number, in place order, so
   each one is exactly what a single snap gives (status, minimum sizes, maximized windows restored without
   activation, the deferred re-check, square corners, un-snap on drag); after step 5 it usually finds the
   window on its cell and moves nothing. A window `ToCell` refuses (`busy`, `access-denied`: an elevated
   window while `main.ahk` runs without UI Access) gives its place to the next window, from the reserve of
   step 3 (fix round 1: before, its place stayed empty, and since the refused window was taken again on
   every press, the second press never rotated). The Alt mask of section 9 goes out once, at the start of
   the press, not once per window (fix round 1; section 9 says what six of them did).
7. **Stacking** (`_Raise`): the wanted top-down order is the active window, then the placed windows most
   recent first. When the stacking over the work area already starts that way (the usual case), nothing
   is touched; otherwise each goes to the top of the normal band with topmost-then-not-topmost, the least
   recent first, so the active one ends on top. Always-on-top windows stay above. Making a window not
   topmost also clears always-on-top on its owners and on the windows it owns, so `_ToTop` gives it back
   to those that had it (fix round 1: an always-on-top palette owned by a placed window lost it for
   good). When the active window is hung or was refused, nothing is raised: moving it would wait for it,
   and raising the others alone would cover the window the user is in. Measured:
   `SetWindowPos(h, <window above>)` from `main.ahk` returned success and left a window that had to move up
   where it was (a test raised a decoy over the taken windows; the first version kept it on top of one of
   them).
8. **Focus**: nothing is activated. Minimized windows are never taken, so step 8 of section 4 never
   restores-and-activates one here.
9. **Report**: `SnapSplit.Last` and the return value `{name, status, rotated, active, monitor, hwnds (by
   place), results (each window's snap result), refused ([{hwnd, reason}]), ms, stage}`; one JSON line in
   `SnapSplit.LogFile` (environment variable `SNAP_SPLIT_LOG` at start; `test/vm.sh main` sets it), with
   `stage` = Prestage's rounds (`6 sent, 35 ms; 1 sent, 58 ms`); a tooltip when the whole press took
   400 ms or more. `ms` runs to the end of the last `ToCell`, whose responsiveness check (`WM_NULL`, up
   to 200 ms) waits for apps still busy laying themselves out, so it is longer than the time to the last
   window in place (six maximized windows at 150%: 130 to 265 ms here, 42 to 242 ms on screen).
10. **Held key**: a key's auto-repeat is ignored until the key is released. The release comes from a
    key-up hotkey (`~*<key> up`, passed on unchanged) that `SnapSplitBind` adds beside each layout key;
    the layout key itself runs Critical to the end of its thread and is buffered (`"B"`). Measured with a
    probe script: with Critical turned off before the thread ended, a release and a new press that came
    in during a 200 ms press ran as: the release at once, the new press dropped (its hotkey's thread was
    still running). The first version polled `GetKeyState(key, "P")` on a 20 ms timer, which cannot run
    while a layout holds Critical, so a real second press during a slow layout counted as auto-repeat. A
    key whose release was never seen counts as released after 1.5 s without a press. `split-keys.ahk held`
    tests both with synthetic keys; a real keyboard was not tried.

### Recency: what was tried, what is used, what it gets wrong

The first build kept an activation history from `EVENT_SYSTEM_FOREGROUND` and fell back on the stacking
order. On the VM it took the wrong windows: of 7 activations a test made with `WinActivate`, 3 raised no
event at all, in `main.ahk` and in a separate logging process alike, although each window became the
foreground window and came to the top (logged side by side; Windows Terminal, the console, VS Code and
Notepad were among the missed ones; earlier the same in 2 of 6 layouts of a full run). The history then put
a window you had left earlier ahead of the one you were in before. The stacking order had every case right,
so it is the source for every ordinary window.

Always-on-top windows have a stacking order of their own, above all others, so the stacking order cannot
say when one was used. The round-1 build put them after every other window; the verifier activated
Explorer, an always-on-top window, then Notepad, pressed Ctrl+Win+Alt+2, and got Notepad and Explorer, with
the always-on-top window, the one used just before Notepad, left floating over both halves. Fix round 1:
`SnapSplit.Init` registers a shell hook (`RegisterShellHookWindow`: `HSHELL_WINDOWACTIVATED` and
`HSHELL_RUDEAPPACTIVATED`, what the taskbar follows) and `EVENT_SYSTEM_FOREGROUND`, and numbers every
activation either reports. Measured with `test/fgprobe.ahk` over the verifier's sequence and ten more
`WinActivate` activations: the shell hook reported all of them, `EVENT_SYSTEM_FOREGROUND` missed Notepad
twice; together they miss less than either. When an always-on-top window is activated, the ordinary window
on top of the stacking at that moment is remembered as its anchor. `Recent` puts it just before its anchor
(every ordinary window above the anchor now was activated after it); if the anchor was activated again
since, before the first ordinary window not activated since it; one never seen active (activated before
`main.ahk` started) after every ordinary window, as before.

What this gets wrong: a window that comes to the top without being activated (a program that raises its
window in the background, a window another program raised) counts as more recent than the window you were
in before it; `split-keys.ahk zorder` shows exactly that, on purpose. An always-on-top window whose
activation neither hook reported, or one activated before `main.ahk` started, counts after every ordinary
window. Clicking a window, Alt+Tab and the taskbar all activate, and activating raises, so ordinary use
gives the right order.

### Measured

Timing from the key-down event to the last DWM frame change of any window (the verifier's method of round
1: `lv.ahk speed`, a separate process polling every window's frame; within about 16 ms). Median / worst ms,
10 presses each unless noted; every window activated again in a new order before each press. Fix round 1,
on the final code at 1280x800 100% and 1920x1080 150% (`test/artifacts/fix-round-1/speed100`, `speed150b`;
VM busy only with this):

| Layout | 1280x800 100% | 1920x1080 150% | second press, 100% / 150% |
| --- | --- | --- | --- |
| 1 top / bottom | 13 / 16 | 17 / 25 | 12 / 32, 12 / 19 |
| 2 left / right | 17 / 23 | 19 / 35 | 12 / 19, 17 / 20 |
| 3 three columns | 17 / 40 | 24 / 37 | 17 / 30, 16 / 21 |
| 4 four-way | 18 / 23 | 24 / 53 | 11 / 20, 12 / 59 |
| 5 25 / 50 / 25 | 22 / 31 | 20 / 61 | 21 / 26, 21 / 25 |
| 5 with VS Code, Terminal, Notepad | 29 / 113 | 51 / 71 | 20 / 54, 44 / 150 |
| 6 six-way | 26 / 48 | 32 / 113 | 21 / 67, 16 / 32 |
| 4 from four maximized (5 presses) | 39 / 41 | 28 / 80 | |
| 6 from six maximized, all fit | 46 / 79 | 60 / 97 | |
| 6 from six maximized, Terminal and Edge too wide (10 + 30 presses) | 75 / 100, 75 / 178 | 98 / 133, 94 / 207 | |

At 1920x1080 125% (`speed125`): key 5 23 / 48, key 6 35 / 64, six maximized 61 / 92, six maximized with
Terminal and Edge 81 / 113 (30 presses); 420 placements, all exact or anchored. (Round-1 verifier: 55 / 85,
105 / 140 and 205 / 273.)

Before the fix (round-1 verifier, same method): six maximized with Terminal and Edge at 150% 272 / 501 ms
over 65 presses, at 100% 202 / 289; this build's baseline before the change, 256 / 372 (15 presses). What
made the difference: the parallel first moves (step 5) and the restored-inset guess of section 4 step 8,
which together leave `ToCell` nothing to move (`moves: 0` in the log); the restored-inset guess alone cut
the six-maximized median at 150% from 186 to 90 ms. All 780 window placements of each timing set ended
exactly on their cells or, for a window held by its own minimum, anchored as section 5 says (checked from
the final frames the timing tool recorded).

The slowest remaining case is Windows Terminal leaving maximized into a right-hand column at 150%: its first
move puts it at its minimum width (696 px for a 640 px cell) from the cell's left edge, off the right of the
screen, and it is pulled back into the work area only by the second round, when Terminal has finished laying
itself out (up to 200 ms after the press). Terminal's minimum is not known before it has refused once.
`SnapSplit.Apply`'s own `ms` (to the end of the last `ToCell`) is longer than the time on screen, because
`ToCell`'s responsiveness check waits for apps still busy laying themselves out: 130 to 265 ms for six
maximized windows at 150%.

Every part of `split-keys.ahk all` passed at 1280x800 100% and 1920x1080 150% on the final code, with
zero desktop pixels in the two-backdrop count (`test/artifacts/fix-round-1/split-keys-*-final.jsonl`); the
seams are the windows' own border pixels (`seamsheet.py` sheets in `fix-round-1/sheets*`). `keytip.ahk`:
no access-key badges in any of the 6 orders at either display. `snap-test.ahk` passed at D4 and D1 after
the change to step 8 (scenario 20 once failed on a file-sharing error in the harness's registry read and
passed when run again), and so did `snap-keys.ahk`, `picker-test.ahk` and `picker-keys.ahk` at D1.

Not covered: a real keyboard (the held-key guard is tested with synthetic keys); more than one monitor (a
window coming from a monitor with another scale gets `WM_DPICHANGED` after the move and may resize itself;
the library's re-check after 100 ms puts it back, measured for single snaps only); a non-elevated
`main.ahk` with elevated windows (everything on the VM runs elevated; the refusal path is tested with a hung
window instead); the shell-hook recency with real mouse clicks and Alt+Tab (tested with `WinActivate`).
