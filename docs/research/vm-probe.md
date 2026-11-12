# Visible frame versus the rectangle AutoHotkey sees: measurements on the Windows 11 VM

Measured on 2026-11-11 on the VM described in [`vm-setup.md`](vm-setup.md) (Windows 11 25H2 build
26200.8037, AutoHotkey v2.0.30, one monitor) with the scripts in [`test/`](../../test/README.md).
Raw output of every run is in [`data/`](data/) as JSON lines; every number below comes from those files.

Words used here:

- **rect**: `GetWindowRect`. What `WinGetPos` returns and `WinMove` sets.
- **frame**: `DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS = 9)`. What the user sees.
- **insets**: rect minus frame per side, written `left/top/right/bottom`, positive when the rect is
  bigger. `7/0/7/7` means 7 invisible pixels left, right and below, none above.
- **compensated move**: `WinMove(x - l, y - t, w + l + r, h + t + b)` with the insets `l/t/r/b`
  measured on that window immediately before. `MoveFrameOnce()` in `test/lib/winprobe.ahk`.
- **arranged**: `IsWindowArranged(hwnd)` = 1. The state Windows' own snap (Win+Arrow, Snap Layouts)
  leaves on a window.
- **virtualized**: a window whose own DPI is lower than the monitor's (a DPI-unaware app at 125% or
  150%, or a system-aware app that was running when the scale changed). Windows bitmap-stretches it.

All coordinates are physical pixels; the probes make their thread per-monitor-v2 DPI aware.

## What a designer needs to know

1. **Measure the insets per window at snap time; never assume 7.** At 100% they are `7/0/7/7` for
   20 of 24 window kinds, `5/0/5/5` for Windows 11 Notepad, `6/0/6/6` for a caption-less resizable
   window and `0/0/0/0` for borderless windows. At 125% the same kinds give 8, 7, 7, 0; at 150% they
   give 9, 7, 8, 0. VS Code had 9 when opened at 150% and 7 when it was already open while the scale
   changed. System metrics do not predict any of this (section 1).
2. **One compensated `WinMove` lands the frame exactly, immediately.** At 100% every window that was
   able to take the requested size hit the target on the first pass with error `0/0/0/0`, and rect
   and frame never changed again after the call returned (polled every 2 ms for 1.2 s, 21 windows).
   A second pass never fixed anything. Read the frame back once to detect a refusal; do not loop
   (sections 3 and 6).
3. **A window that misses does so because of its minimum or maximum size**, and it keeps its left
   and top edge and spills right or down: Edge is at least 502 px wide, Terminal 466, Task Manager
   502, Paint 690, VS Code 402 x 271, Calculator 502 px high (100%; they grow with the scale).
   The snapper needs a policy for that; anchoring to left/top is what Windows does by itself
   (section 4).
4. **Console and Terminal windows did not quantize.** conhost and Windows Terminal 1.18 took every
   one of 21 consecutive widths and 21 heights to the pixel (section 5).
5. **The DWM frame is where the pixels are.** For every non-virtualized window, active or
   inactive, floating at 100%, 125% and 150% and arranged at 100%, the first window pixel sits
   exactly on the frame edge on all four sides (section 7).
6. **Corners can be squared from outside.** `DwmSetWindowAttribute(hwnd, 33, 1)`
   (`DWMWA_WINDOW_CORNER_PREFERENCE` = `DWMWCP_DONOTROUND`) returned `S_OK` on every window of every
   other process tried and the desktop pixels in the corners went from 12-14 (31 at 150%) to 0.
   Setting 0 brings the rounding back. Read the old value first: VS Code sets 2 on its own window
   (section 8).
7. **Six windows of six different kinds tiled 3x2 with shared edges showed 0 desktop pixels and 0
   overlap** once the corners were squared (326 corner pixels at 100% when they were not), at
   1280x800, 1360x768, and 1920x1080 at 125% and 150%. The same layout with plain `WinMove` showed
   44,819 desktop pixels (section 9).
8. **Floating windows have a translucent border.** The outermost 1 px of the frame (2 px at 150%)
   is about 57% opaque, so the wallpaper tints the 2 px seam between two snapped windows. Windows'
   own snap replaces it with an opaque `757575` line. `DWMWA_BORDER_COLOR` (34) set to an explicit
   colour from outside makes it opaque; set to "none" it opens real gaps on classic windows
   (section 8).
9. **Restore first, and decide about "arranged".** Maximized windows have insets `8/8/8/8` and a rect
   that sticks out of the monitor; minimized windows sit at `-32000,-32000`. An arranged window
   reports "not maximized" to `WinGetMinMax`, moves fine and exactly, **stays arranged** (square
   corners, pre-snap size remembered), and only `SW_RESTORE`, `SW_SHOWNORMAL` or
   `SetWindowPlacement` clear that (section 2).
10. **The thread must be DPI aware.** A stock AutoHotkey v2 thread is system aware. In a DPI-unaware
    context the rect is virtualized and the frame is not, the "insets" come out as `73/33/-361/-227`
    and a compensated move lands 50 px off. `DllCall("SetThreadDpiAwarenessContext", "ptr", -4,
    "ptr")` fixes it (section 10).
11. **Virtualized windows cannot always be placed exactly.** At 150% each of their edges can reach
    at best two of every three pixel coordinates (at 125%: seven of twelve on the left edge), the
    insets measured before a move do not hold after it, and their DWM frame can be 1 px smaller than
    what is painted. This is the one case where "tiny size adjustments" must be made to the
    neighbours, not to the window (section 10).
12. **No AutoHotkey fork is needed.** Every measurement and every working move in this document was
    made from a stock v2.0.30 script through `DllCall` (section 12).

## 1. Insets per window kind

`test/apps.ahk open`, then `test/vm.sh run apps.ahk list`. Restored (floating) windows.

| kind | window | class | 100% | 125% | 150% | 150%, window opened at 100% then scale changed |
| --- | --- | --- | --- | --- | --- | --- |
| `win32` | Font Viewer, classic resizable Win32 | `FontViewWClass` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `regedit` | Registry Editor, classic resizable Win32 | `RegEdit_RegEdit` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `charmap` | Character Map, fixed-size dialog | `#32770` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `notepad` | Windows 11 Notepad (packaged) | `Notepad` | `5/0/5/5` | `7/0/7/7` | `7/0/7/7` | `7/0/7/7` |
| `explorer` | File Explorer | `CabinetWClass` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `conhost` | classic console host | `ConsoleWindowClass` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `terminal` | Windows Terminal 1.18 | `CASCADIA_HOSTING_WINDOW_CLASS` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `edge` | Edge (Chromium) | `Chrome_WidgetWin_1` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `vscode` | VS Code 1.146 (Electron) | `Chrome_WidgetWin_1` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `7/0/7/7` |
| `calc` | Calculator (UWP frame host) | `ApplicationFrameWindow` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `settings` | Settings (UWP frame host) | `ApplicationFrameWindow` | `7/0/7/7` | not measured | not measured | not measured |
| `paint` | Windows 11 Paint (packaged) | `MSPaintApp` | `7/0/7/7` | not measured | not measured | not measured |
| `taskmgr` | Task Manager | `TaskManagerWindow` | `7/0/7/7` | not measured | not measured | not measured |
| `gui-resize` | AHK Gui +Resize | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `gui-fixed` | AHK Gui, default (not resizable) | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `gui-tool` | AHK Gui +ToolWindow | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `gui-tool-resize` | AHK Gui +ToolWindow +Resize | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `gui-borderless` | AHK Gui -Caption | `AutoHotkeyGUI` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` virtualized |
| `gui-nocaption-resize` | AHK Gui -Caption +Resize | `AutoHotkeyGUI` | `6/0/6/6` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` virtualized |
| `gui-nocaption-border` | AHK Gui -Caption +Border | `AutoHotkeyGUI` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` virtualized |
| `gui-minmax` | AHK Gui +Resize +MinSize400x300 +MaxSize900x600 | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |
| `gui-pmv2` | AHK Gui +Resize, per-monitor-v2 thread | `AutoHotkeyGUI` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `9/0/9/9` |
| `gui-unaware` | AHK Gui +Resize, DPI-unaware thread | `AutoHotkeyGUI` | `7/0/7/7` | `9/0/9/9` virtualized | `11/0/11/11` virtualized | `11/0/11/11` virtualized |
| `ahk-main` | AutoHotkey main window | `AutoHotkey` | `7/0/7/7` | `8/0/8/8` | `9/0/9/9` | `11/0/11/11` virtualized |

- Top is 0 for every restored window at every scale.
- Insets did not change with size or position for non-virtualized windows (five different target
  rectangles per window), except at degenerate sizes: a fixed-size or console window squeezed to
  40 x 27 reported `7/0/7/0`.
- Being active or inactive, arranged or floating, rounded or squared made no difference to the insets.
- Not resizable, tool window and resizable windows all have `7/0/7/7` at 100%: the lead that fixed
  and tool windows differ is **refuted** on this build. Chromium (Edge) and Electron (VS Code) also
  have `7/0/7/7` at 100%.
- What the insets are not: at 100% `SM_CXSIZEFRAME + SM_CXPADDEDBORDER` = 8, at 125% 9, at 150% 11,
  while the measured insets are 7, 8 and 9. Do not compute; measure.

Window styles of the kinds, for reference:

| kind | style | exstyle | flags (x = extended style) | DPI awareness |
| --- | --- | --- | --- | --- |
| `win32` | `0x16CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | system |
| `regedit` | `0x16CF0000` | `0x00000110` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | per-monitor |
| `charmap` | `0x94CA004C` | `0x00010100` | BORDER CAPTION DLGFRAME MINBOX POPUP SYSMENU xWINDOWEDGE | per-monitor |
| `notepad` | `0x14CF0000` | `0x00000110` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | per-monitor |
| `explorer` | `0x14CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | per-monitor |
| `conhost` | `0x14EF0000` | `0x000C0110` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xAPPWINDOW xLAYERED xWINDOWEDGE | per-monitor |
| `terminal` | `0x14CF0000` | `0x00200100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | per-monitor |
| `edge` | `0x16CF0000` | `0x00200100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | per-monitor |
| `vscode` | `0x14C70000` | `0x00200100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | per-monitor |
| `calc` | `0x94CF0000` | `0x00200100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | per-monitor |
| `settings` |  |  | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | not recorded |
| `paint` |  |  | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xNOREDIRECTIONBITMAP xWINDOWEDGE | not recorded |
| `taskmgr` |  |  | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | not recorded |
| `gui-resize` | `0x94CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xWINDOWEDGE | system |
| `gui-fixed` | `0x94CA0000` | `0x00000100` | BORDER CAPTION DLGFRAME MINBOX POPUP SYSMENU xWINDOWEDGE | system |
| `gui-tool` | `0x94CA0000` | `0x00000180` | BORDER CAPTION DLGFRAME MINBOX POPUP SYSMENU xTOOLWINDOW xWINDOWEDGE | system |
| `gui-tool-resize` | `0x94CF0000` | `0x00000180` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xTOOLWINDOW xWINDOWEDGE | system |
| `gui-borderless` | `0x940A0000` | `0x00000000` | MINBOX POPUP SYSMENU | system |
| `gui-nocaption-resize` | `0x940F0000` | `0x00000100` | MAXBOX MINBOX POPUP SYSMENU THICKFRAME xWINDOWEDGE | system |
| `gui-nocaption-border` | `0x948A0000` | `0x00000000` | BORDER MINBOX POPUP SYSMENU | system |
| `gui-minmax` | `0x94CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xWINDOWEDGE | system |
| `gui-pmv2` | `0x94CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xWINDOWEDGE | per-monitor |
| `gui-unaware` | `0x94CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX POPUP SYSMENU THICKFRAME xWINDOWEDGE | unaware |
| `ahk-main` | `0x14CF0000` | `0x00000100` | BORDER CAPTION DLGFRAME MAXBOX MINBOX SYSMENU THICKFRAME xWINDOWEDGE | system |

What an uncompensated `WinMove(0, 0, 640, 752)` leaves between the frame and the target, at 100%
(`probe.ahk naive`):

| kind | gap left | gap top | gap right | gap bottom |
| --- | --- | --- | --- | --- |
| `win32` | 7 | 0 | 7 | 7 |
| `regedit` | 7 | 0 | 7 | 7 |
| `charmap` | 7 | 0 | 7 | 7 |
| `notepad` | 5 | 0 | 5 | 5 |
| `explorer` | 7 | 0 | 7 | 7 |
| `conhost` | 7 | 0 | 7 | 7 |
| `terminal` | 7 | 0 | 7 | 7 |
| `edge` | 7 | 0 | 7 | 7 |
| `vscode` | 7 | 0 | 7 | 7 |
| `calc` | 7 | 0 | 7 | 7 |
| `gui-resize` | 7 | 0 | 7 | 7 |
| `gui-fixed` | 7 | 0 | 7 | 7 |
| `gui-tool` | 7 | 0 | 7 | 7 |
| `gui-tool-resize` | 7 | 0 | 7 | 7 |
| `gui-borderless` | 0 | 0 | 0 | 0 |
| `gui-nocaption-resize` | 6 | 0 | 6 | 6 |
| `gui-nocaption-border` | 0 | 0 | 0 | 0 |
| `gui-minmax` | 7 | 0 | 7 | 120 |
| `gui-pmv2` | 7 | 0 | 7 | 7 |
| `gui-unaware` | 7 | 0 | 7 | 7 |
| `ahk-main` | 7 | 0 | 7 | 7 |

(`gui-minmax` stops at its maximum height, hence 120.)

## 2. Maximized, minimized, arranged

`probe.ahk states`, 100%, work area `0,0 1280x752`.

| kind | maximized rect | maximized frame | maximized insets | minimized rect | after Win+Left: rect / frame | restore returns the same frame |
| --- | --- | --- | --- | --- | --- | --- |
| `win32` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `regedit` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `charmap` | `-8,-8 1296x816` | `0,0 1280x800` | `8/8/8/8` | `-32000,-32000 160x28` | ignored | yes |
| `notepad` | `-8,-8 1296x768` | `0,0 1280x754` | `8/8/8/6` | `-32000,-32000 160x28` | `-5,0 650x757` / `0,0 640x752` | yes |
| `explorer` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `conhost` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `terminal` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `edge` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `vscode` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `calc` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | NO |
| `settings` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `paint` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 704x759` / `0,0 690x752` | yes |
| `taskmgr` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `gui-resize` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `gui-fixed` | `-8,-8 1296x816` | `0,0 1280x800` | `8/8/8/8` | `-32000,-32000 160x28` | ignored | yes |
| `gui-tool` | `-8,-8 1296x816` | `0,0 1280x800` | `8/8/8/8` | `0,724 160x28` | ignored | yes |
| `gui-tool-resize` | `-8,-8 1296x816` | `0,0 1280x800` | `8/8/8/8` | `0,724 160x28` | ignored | yes |
| `gui-borderless` | `0,0 1280x800` | `0,0 1280x800` | `0/0/0/0` | `-32000,-32000 160x28` | ignored | yes |
| `gui-nocaption-resize` | `-7,-7 1294x814` | `0,0 1280x800` | `7/7/7/7` | `-32000,-32000 160x28` | `-6,0 652x758` / `0,0 640x752` | yes |
| `gui-nocaption-border` | `-1,-1 1282x802` | `-1,-1 1282x802` | `0/0/0/0` | `-32000,-32000 160x28` | ignored | yes |
| `gui-minmax` | `-8,-8 916x639` | `0,0 900x623` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x639` / `0,0 640x632` | yes |
| `gui-pmv2` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `gui-unaware` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |
| `ahk-main` | `-8,-8 1296x768` | `0,0 1280x752` | `8/8/8/8` | `-32000,-32000 160x28` | `-7,0 654x759` / `0,0 640x752` | yes |

- A maximized normal window: rect `-8,-8 1296x768`, frame = the work area, insets `8/8/8/8`. Notepad's
  maximized frame is `0,0 1280x754`, 2 px taller than the work area. Windows without a maximize box,
  tool windows and caption-less windows maximize over the whole monitor, taskbar included
  (`0,0 1280x800`); the caption-less bordered one even to `-1,-1 1282x802`.
- At 125% the maximized insets are `9/9/9/9`, at 150% `11/11/11/11` (Notepad `9/9/9/8` and
  `11/11/11/9`).
- Minimized: rect `-32000,-32000 160x28`. Minimized tool windows sit at `0,724` instead (they have
  no taskbar button). A DPI-unaware window at 150% reported `-48000,-48000`. Insets read from a
  minimized window are wrong (`7/0/7/0`).
- `WinRestore` after `WinMaximize` gave back exactly the previous frame for every window except
  Calculator, which came back 7 px taller (`700x502` before, `700x509` after).
- Win+Left on this build produced exactly what a compensated move produces: rect `-7,0 654x759`,
  frame `0,0 640x752` (Notepad: rect `-5,0 650x757`). Windows compensates per window too. Paint's
  half is 690 px wide because that is its minimum.
- Fixed-size windows, tool windows (even resizable ones) and caption-less non-resizable windows ignore Win+Left.
- **Not measured:** `WinMove` on a window that is still maximized or minimized.

Clearing the arranged state (`test/arranged.ahk`; identical for Notepad, Explorer, Edge and an
AutoHotkey Gui, Explorer shown):

| kind | call made on the snapped window | arranged after | frame after | placement normal rect after | then compensated move exact | arranged after that move |
| --- | --- | --- | --- | --- | --- | --- |
| `explorer` | WinMove | 1 | `240,90 660x440` | `193,100 714x507` | yes | 1 |
| `explorer` | WinRestore | 0 | `200,100 700x500` | `193,100 714x507` | yes | 0 |
| `explorer` | SetWindowPlacement | 0 | `240,90 660x440` | `233,90 674x447` | yes | 0 |
| `explorer` | ShowNormal | 0 | `240,90 660x440` | `233,90 674x447` | yes | 0 |

- `WinMove` alone leaves the window arranged, and `GetWindowPlacement` keeps the pre-snap rectangle.
  (Windows normally shrinks an arranged window back to that rectangle when the user drags it away;
  a drag was not performed here.)
- `ShowNormal` (`ShowWindow(SW_SHOWNORMAL)`) behaves like `WinRestore`: the window returns to its
  normal rectangle. In its row that rectangle already was the target, left there by the row above.
- `WinRestore` clears it but first jumps the window back to its pre-snap rectangle (one visible
  extra step). `SetWindowPlacement` with `SW_SHOWNORMAL` and the wanted rectangle clears it and
  lands on the target in one call.
- `WinGetMinMax` returns 0 for an arranged window; only `IsWindowArranged` (user32) sees it.
- What arranged changes on screen: corners square, border opaque `757575` instead of translucent
  (section 8). Insets unchanged.

## 3. Does a compensated WinMove land the frame on the target?

`probe.ahk move`: four targets per window, one compensated `WinMove` each, frame read immediately and
again after 100 ms of quiet. Targets at 100%: left half `0,0 640x752`, middle third `427,0 426x752`,
bottom-right sixth `853,376 427x376`, floating `333,111 517x333`. Cells: exact frame on the first pass
out of 4 targets.

| kind | 100% (1280x752) | 125% (1920x1020) | 150% (1920x1008) | misses at 100% |
| --- | --- | --- | --- | --- |
| `win32` | 4/4 | 4/4 | 4/4 |  |
| `regedit` | 4/4 | 4/4 | 4/4 |  |
| `charmap` | 4/4 | 4/4 | 4/4 |  |
| `notepad` | 4/4 | 4/4 | 4/4 |  |
| `explorer` | 4/4 | 4/4 | 3/4 |  |
| `conhost` | 4/4 | 4/4 | 4/4 |  |
| `terminal` | 2/4 | 3/4 | 1/4 | mid-third: asked 426x752, got 466x752; bottom-right-sixth: asked 427x376, got 466x376 |
| `edge` | 2/4 | 3/4 | 1/4 | mid-third: asked 426x752, got 502x752; bottom-right-sixth: asked 427x376, got 502x376 |
| `vscode` | 4/4 | 3/4 | 3/4 |  |
| `calc` | 2/4 | 2/4 | 2/4 | bottom-right-sixth: asked 427x376, got 427x502; odd-floating: asked 517x333, got 517x502 |
| `settings` | 4/4 | not measured | not measured |  |
| `paint` | 0/4 | not measured | not measured | left-half: asked 640x752, got 690x752; mid-third: asked 426x752, got 690x752; bottom-right-sixth: asked 427x376, got 690x493; odd-floating: asked 517x333, got 690x493 |
| `taskmgr` | 2/4 | not measured | not measured | mid-third: asked 426x752, got 502x752; bottom-right-sixth: asked 427x376, got 502x376 |
| `gui-resize` | 4/4 | 4/4 | 4/4 |  |
| `gui-fixed` | 4/4 | 4/4 | 4/4 |  |
| `gui-tool` | 4/4 | 4/4 | 4/4 |  |
| `gui-tool-resize` | 4/4 | 4/4 | 4/4 |  |
| `gui-borderless` | 4/4 | 4/4 | 4/4 |  |
| `gui-nocaption-resize` | 4/4 | 4/4 | 4/4 |  |
| `gui-nocaption-border` | 4/4 | 4/4 | 4/4 |  |
| `gui-minmax` | 2/4 | 1/4 | 1/4 | left-half: asked 640x752, got 640x632; mid-third: asked 426x752, got 426x632 |
| `gui-pmv2` | 4/4 | 4/4 | 4/4 |  |
| `gui-unaware` | 4/4 | 3/4 | 2/4 |  |
| `ahk-main` | 4/4 | 4/4 | 4/4 |  |

- 82 of 96 moves at 100% were exact on the first pass. Every one of the 14 misses is a minimum or
  maximum size. In each of them the left and top error was 0 and the surplus went right or down.
  Four more passes changed nothing, at any scale.
- The frame read straight after `WinMove` returned was already the final one in all 96 moves at 100%, all 84 at 125% and all 84 at 150%.
- `SetWindowPos` with `SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER` gave the same result as
  `WinMove` for the middle-third target on every window.
- `WinMove` took 0.8 to 42 ms to return at 100% (median 4 ms, 90% under 13 ms; the 42 ms was Notepad). At 150% the slowest was 84 ms (Notepad).
- `WinMove` resizes windows that have no resize border (Character Map, default AutoHotkey Gui). Their
  content does not adapt. Whether such windows should be snapped at all is a policy question.
- At 125% and 150% the extra misses are the larger minimum sizes, plus the DPI-unaware window
  (section 10).

## 4. Minimum and maximum size

`probe.ahk minmax`: ask for a 40 x 20 frame, then for 4000 x 3000, read what the window took. Frame
sizes in physical pixels. 100% on 1280x800, 125% and 150% on 1920x1080.

| kind | min 100% | min 125% | min 150% | max 100% | max 125% | max 150% |
| --- | --- | --- | --- | --- | --- | --- |
| `win32` | `286x293` | `327x292` | `392x291` | `1286x813` | `1926x1094` | `1928x1097` |
| `regedit` | `122x32` | `150x39` | `180x47` | `1286x813` | `1926x1094` | `1928x1097` |
| `charmap` | `40x27` | `40x28` | `40x29` | `4000x2993` | `4000x2992` | `4000x2991` |
| `notepad` | `324x197` | `404x246` | `487x296` | `1290x815` | `1928x1095` | `1932x1099` |
| `explorer` | `147x236` | `185x296` | `224x356` | `1286x813` | `1926x1094` | `1928x1097` |
| `conhost` | `40x27` | `40x28` | `40x29` | `1282x761` | `1922x1030` | `1924x1021` |
| `terminal` | `466x77` | `574x82` | `694x88` | `1286x813` | `1926x1094` | `1928x1097` |
| `edge` | `502x83` | `627x104` | `754x125` | `1286x813` | `1926x1094` | `1928x1097` |
| `vscode` | `402x271` | `502x339` | `603x407` | `4000x3000` | `4000x3000` | `4000x3000` |
| `calc` | `322x502` | `400x626` | `478x750` | `1286x813` | `1924x1092` | `1922x1091` |
| `settings` | `348x322` | not measured | not measured | `1286x813` | not measured | not measured |
| `paint` | `690x493` | not measured | not measured | `1286x813` | not measured | not measured |
| `taskmgr` | `502x321` | not measured | not measured | `1286x813` | not measured | not measured |
| `gui-resize` | `122x32` | `150x39` | `180x47` | `1286x813` | `1926x1094` | `1928x1097` |
| `gui-fixed` | `40x27` | `40x28` | `40x29` | `4000x2993` | `4000x2992` | `4000x2991` |
| `gui-tool` | `40x27` | `40x28` | `40x29` | `4000x2993` | `4000x2992` | `4000x2991` |
| `gui-tool-resize` | `40x32` | `40x39` | `41x47` | `1286x813` | `1926x1094` | `1928x1097` |
| `gui-borderless` | `40x20` | `40x20` | `40x20` | `4000x3000` | `4000x3000` | `4000x3000` |
| `gui-nocaption-resize` | `40x20` | `40x20` | `40x20` | `1288x814` | `1928x1095` | `1930x1098` |
| `gui-nocaption-border` | `40x20` | `40x20` | `40x20` | `4000x3000` | `4000x3000` | `4000x3000` |
| `gui-minmax` | `402x332` | `502x414` | `604x497` | `902x632` | `1127x789` | `1354x947` |
| `gui-pmv2` | `122x32` | `150x39` | `180x47` | `1286x813` | `1926x1094` | `1928x1097` |
| `gui-unaware` | `122x32` | `152x40` | `182x48` | `1286x813` | `1927x1096` | `1928x1099` |
| `ahk-main` | `122x32` | `150x39` | `180x47` | `1286x813` | `1926x1094` | `1928x1097` |

- A minimum of `40x..` or a maximum of `4000x..` means the window simply took what was asked: its
  real limit lies beyond the request.
- Minimum sizes scale with DPI (Edge 502 / 627 / 754 wide; Terminal 466 / 574 / 694).
- The default maximum of a resizable window is slightly more than the screen (`1286x813` on 1280x800),
  so a single window can always cover the work area. Windows without a resize border have no maximum.
- conhost has its own maximum (`1282x761` at 100%).
- On 1280x800 a third is 426 or 427 px wide: Edge, Terminal, Task Manager and Paint cannot fit a
  third, Paint cannot fit a half, Calculator cannot fit a half-height cell. With those three in the
  top row of a 3x2 grid (`tile.ahk 3x2 edge terminal calc notepad explorer regedit`) the frames
  overlapped their neighbours by 97,042 px in total; no gap pixel.

## 5. Size quantization

`probe.ahk quant`, 100%: 21 consecutive widths (600 to 620) and 21 consecutive heights (400 to 420)
requested on each of the 21 windows.

| Result | Windows |
| --- | --- |
| every width and height taken exactly, position unchanged | all 20 others, **including `conhost` and `terminal`** |
| all 21 heights refused (minimum height 502) | `calc` |

The lead that consoles resize in whole character cells is **refuted for programmatic moves** on this
build (conhost of Windows 26200, Windows Terminal 1.18.10301.0). Interactive drag-resizing and the
legacy console mode were not measured.

Real quantization does exist, for virtualized windows: section 10.

## 6. How long until the window has settled

`probe.ahk settle`, 100%: after each call, rect and frame were polled every 2 ms (1 ms timer
resolution) for 1.2 to 1.5 s and every change was recorded.

| kind | WinMove returns after (ms) | WinMaximize (ms) | WinRestore (ms) | rect/frame changes seen after the call returned: move / maximize / restore / restore+move |
| --- | --- | --- | --- | --- |
| `win32` | 6.3 | 10.0 | 6.8 | 0 / 0 / 0 / 0 |
| `regedit` | 11.3 | 13.2 | 9.6 | 0 / 0 / 0 / 0 |
| `charmap` | 3.7 | 6.1 | 7.1 | 0 / 0 / 0 / 0 |
| `notepad` | 12.7 | 71.0 | 17.7 | 0 / 0 / 0 / 0 |
| `explorer` | 21.9 | 18.3 | 15.7 | 0 / 0 / 0 / 0 |
| `conhost` | 4.5 | 9.8 | 7.1 | 0 / 0 / 0 / 0 |
| `terminal` | 3.0 | 4.8 | 12.2 | 0 / 0 / 0 / 0 |
| `edge` | 8.4 | 13.4 | 11.0 | 0 / 0 / 0 / 0 |
| `vscode` | 2.9 | 6.2 | 4.2 | 0 / 0 / 0 / 0 |
| `calc` | 6.2 | 14.7 | 8.7 | 0 / 0 / 0 / 0 |
| `gui-resize` | 3.8 | 6.6 | 3.8 | 0 / 0 / 0 / 0 |
| `gui-fixed` | 4.2 | 6.6 | 4.3 | 0 / 0 / 0 / 0 |
| `gui-tool` | 4.7 | 6.5 | 5.2 | 0 / 0 / 0 / 0 |
| `gui-tool-resize` | 3.4 | 9.7 | 3.5 | 0 / 0 / 0 / 0 |
| `gui-borderless` | 3.9 | 8.1 | 4.3 | 0 / 0 / 0 / 0 |
| `gui-nocaption-resize` | 3.5 | 4.9 | 7.0 | 0 / 0 / 0 / 0 |
| `gui-nocaption-border` | 3.2 | 5.5 | 5.7 | 0 / 0 / 0 / 0 |
| `gui-minmax` | 3.3 | 5.2 | 3.3 | 0 / 0 / 0 / 0 |
| `gui-pmv2` | 3.0 | 5.5 | 3.4 | 0 / 0 / 0 / 0 |
| `gui-unaware` | 3.0 | 7.5 | 4.7 | 0 / 0 / 0 / 0 |
| `ahk-main` | 6.8 | 11.6 | 7.4 | 0 / 0 / 0 / 0 |

- Zero changes after the call returned, for every window and every operation, including "restore
  from maximized immediately followed by a compensated move" (the move survived; Calculator missed
  only by its minimum height).
- So on this VM there is nothing to wait for: `WinMove`, `WinMaximize` and `WinRestore` are
  synchronous as far as rect and frame are concerned. No app re-laid itself out later.
- **Not measured:** how long the visual animation runs on screen (the pixel checks simply waited
  500 ms), hung or very busy apps, and slower machines.

## 7. DWM frame checked against screen pixels

`pixelcheck.ahk`: each window alone over a magenta backdrop at frame `300,120 640x420`, screen
grabbed with `BitBlt`, each side scanned from 30 px outside inwards at five points for the first
pixel that is not backdrop. Offset 0 = the first window pixel is exactly the frame's edge pixel.
100%, floating windows; last column the same windows after Win+Left (arranged).

| kind | edge offset l/t/r/b, active | inactive | desktop px in each 16x16 corner tl/tr/bl/br | after DONOTROUND | after reset | attr 33 read: before > set > reset | frame-edge pixel (right side, over magenta) | edge offset with BORDER_COLOR none | arranged: corner px / edge pixel |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `win32` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | `0/0/0/0` / `757575` |
| `regedit` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | `0/0/0/0` / `757575` |
| `charmap` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | cannot be snapped |
| `notepad` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `0/0/0/0` | `0/0/0/0` / `757575` |
| `explorer` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `0/0/0/0` | `0/0/0/0` / `757575` |
| `conhost` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | `0/0/0/0` / `757575` |
| `terminal` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `8E2F8E` | `-1/-1/-1/-1` | `0/0/0/0` / `757575` |
| `edge` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `0/0/0/0` | `0/0/0/0` / `757575` |
| `vscode` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `2 > 1 > 0` | `B52FB5` | `0/0/0/0` | `0/0/0/0` / `757575` |
| `calc` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/-1/-1/-1` | `0/0/0/0` / `757575` |
| `settings` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/-1/-1/-1` | not measured |
| `paint` | `0/0/[30,30,11,0,0]/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `F7EAF7` | `0/0/0/0` | not measured |
| `taskmgr` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `0/0/0/0` | not measured |
| `gui-resize` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | `0/0/0/0` / `757575` |
| `gui-fixed` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | cannot be snapped |
| `gui-tool` | `0/0/0/0` | `0/0/0/0` | `3/3/3/3` | `0/0/0/0` | `3/3/3/3` | `0 > 1 > 0` | `C22FC2` | `-1/0/-1/-1` | cannot be snapped |
| `gui-tool-resize` | `0/0/0/0` | `0/0/0/0` | `3/3/3/3` | `0/0/0/0` | `3/3/3/3` | `0 > 1 > 0` | `C22FC2` | `-1/0/-1/-1` | cannot be snapped |
| `gui-borderless` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0 > 1 > 0` | `6A1B9A` | `0/0/0/0` | cannot be snapped |
| `gui-nocaption-resize` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | `0/0/0/0` / `757575` |
| `gui-nocaption-border` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0 > 1 > 0` | `646464` | `0/0/0/0` | cannot be snapped |
| `gui-minmax` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | not measured |
| `gui-pmv2` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | not measured |
| `gui-unaware` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | not measured |
| `ahk-main` | `0/0/0/0` | `0/0/0/0` | `14/12/12/12` | `0/0/0/0` | `14/12/12/12` | `0 > 1 > 0` | `AE2FAE` | `-1/0/-1/-1` | not measured |

- Edge offset is `0/0/0/0` everywhere: left, top, right and bottom of the DWM frame are the first and
  last window pixels. (Paint, while active, showed something of its own 11 to 30 px outside its
  right edge at three of five sample points; inactive it was `0/0/0/0`.)
- Independent check with `winvm screenshot` and `test/gapcheck.py --frames` on four separated
  windows (Notepad, Edge, Terminal, caption-less Gui): offset 0 on every side that had desktop next
  to it.
- The frame-edge pixel of a floating window is a blend of border and whatever is behind
  (`AE2FAE` over magenta, `2FA62F` over green): the border is translucent. Arranged windows
  have an opaque `757575` there. Borderless windows have app pixels up to the edge.
- Drop shadows darken the backdrop outside the frame but never change its hue: values from
  `EB00EB` down to `680068` (Terminal, active, below the window) were seen within 5 px of the edge.

125% and 150% (1920x1080, windows opened fresh at that scale):

| kind | 125% edge offset | 125% corner px | 125% after DONOTROUND | 150% edge offset | 150% corner px | 150% after DONOTROUND |
| --- | --- | --- | --- | --- | --- | --- |
| `win32` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `regedit` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `charmap` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `notepad` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `explorer` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `conhost` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `terminal` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `edge` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `vscode` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `calc` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-resize` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-fixed` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-tool` | `0/0/0/0` | `5/5/5/5` | `0/0/0/0` | `0/0/0/0` | `8/8/8/6` | `0/0/0/0` |
| `gui-tool-resize` | `0/0/0/0` | `5/5/5/5` | `0/0/0/0` | `0/0/0/0` | `8/8/8/6` | `0/0/0/0` |
| `gui-borderless` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` |
| `gui-nocaption-resize` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-nocaption-border` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` | `0/0/0/0` |
| `gui-minmax` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-pmv2` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |
| `gui-unaware` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `1/0/1/1` | `22/22/14/14` | `0/0/0/15` |
| `ahk-main` | `0/0/0/0` | `21/21/21/21` | `0/0/0/0` | `0/0/0/0` | `31/31/31/31` | `0/0/0/0` |

- The border is 1 px at 100% and 125% and 2 px at 150%.
- `gui-unaware` at 150% paints 1 px outside its DWM frame on the left, right and bottom
  (`1/0/1/1`): for virtualized windows the frame is only accurate to a pixel.

## 8. Corners and borders

Rounded corners appear on this VM only with `ForceEffectMode` (see vm-setup.md); the numbers below
were taken with it on.

| Fact | Measured |
| --- | --- |
| Desktop pixels showing in each corner of a floating window (inside the frame, 16x16 box) | 100%: 14 top-left, 12 others. 125%: 21. 150%: 31 |
| Same for tool windows (smaller radius) | 100%: 3. 125%: 5. 150%: 8 (6 bottom-right) |
| Borderless (`-Caption`) and caption-less bordered windows | 0: never rounded |
| Arranged windows (after Win+Left) | 0: Windows squares them itself |
| After `DwmSetWindowAttribute(hwnd, 33, 1)` from another process | 0 on all 24 kinds at 100%, on all 21 at 125%, on 20 of 21 at 150% (the DPI-unaware window kept 15 px in its bottom-right corner); HRESULT `0x00000000` every time |
| After setting it back to 0 | rounding returns (same counts as before) |
| `DwmGetWindowAttribute(hwnd, 33)` | works: read 0 before, 1 after set, 0 after reset. VS Code read **2** before (`DWMWCP_ROUND`, set by the app itself) |
| Does squaring move the frame or change the insets? | no |
| `DwmSetWindowAttribute(hwnd, 34, 0x00757575)` (`DWMWA_BORDER_COLOR`) from another process | border becomes opaque `757575` (seam pixels `686868 / 757575` instead of `A02AA0 / A62FA6`) |
| `DWMWA_BORDER_COLOR` = `0xFFFFFFFE` (none) | accepted. Classic windows, consoles, UWP frames and AutoHotkey Guis then show desktop in their outermost pixel on left, right and bottom (`-1/0/-1/-1`, `-2` at 150%); Notepad, Explorer, Edge, VS Code, Paint, Task Manager paint their own content there (`0/0/0/0`) |

The corner shape at 100%, top-left 10x10 pixels of the frame (`.` desktop, `#` window):

```
.....#####
....######
..########
..########
.#########
##########
```

- The attribute stays until the window is destroyed or someone sets it again. Whether an app
  re-applies its own preference later (VS Code) was **not measured**.
- The active window's shadow falls on its neighbours (seam pixel `686868` next to `757575` above).
  That is shading, not a gap.

## 9. Tiling: the gap test

`tile.ahk`: cell edges `x[i] = left + Round(i * width / cols)`, each window moved with one
compensated pass (up to four when it missed), all raised over the backdrop, screen grabbed over
magenta and over green, desktop pixels counted. "corner px" = desktop pixels within 10 px of a cell
corner, "gap px" = desktop pixels anywhere else in the work area, "overlap px" from the DWM frames.

| display | grid | windows, row by row | mode | frame error per side | gap px | corner px | overlap px | pixels across first vertical seam (3 left, 3 right) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1280x800 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated | all 0 | 0 | 326 | 0 | `E2E2E2 E0E0E0 A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1280x800 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | naive | notepad -5/0/-5/-5; explorer -7/0/-7/-7; conhost -7/0/-7/-7; vscode -7/0/-7/-7; win32 -7/0/-7/-7; regedit -7/0/-7/-7 | 44819 | 2097 | 0 | `DC00DC DD00DD DD00DD / DD00DD DD00DD DD00DD` |
| 1280x800 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square | all 0 | 0 | 0 | 0 | `E2E2E2 DFDFDF A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1280x800 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square + border 757575 | all 0 | 0 | 0 | 0 | `E2E2E2 DFDFDF 686868 / 757575 FFFFFF FFFFFF` |
| 1280x800 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square + border none | all 0 | 3230 | 114 | 0 | `E2E2E2 DFDFDF CECECE / E8E8E8 FFFFFF FFFFFF` |
| 1280x800 100% | 3x2 | edge, terminal, calc, notepad, explorer, regedit | compensated + square | edge 0/0/75/0; terminal 0/0/40/0; calc 0/0/0/126 | 0 | 0 | 97042 | `C9C9C9 C4C4C4 BEBEBE / 9F9F9F 0C0C0C 0C0C0C` |
| 1360x768 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square | all 0 | 0 | 0 | 0 | `E2E2E2 DFDFDF A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1360x768 100% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated | all 0 | 0 | 326 | 0 | `E2E2E2 E0E0E0 A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1920x1080 125% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated | all 0 | 0 | 527 | 0 | `E1E1E1 DFDFDF A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1920x1080 125% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | naive | notepad -7/0/-7/-7; explorer -8/0/-8/-8; conhost -8/0/-8/-8; vscode -8/0/-8/-8; win32 -8/0/-8/-8; regedit -8/0/-8/-8 | 75508 | 2290 | 0 | `DD00DD DE00DE DE00DE / DE00DE DE00DE DE00DE` |
| 1920x1080 125% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square | all 0 | 0 | 0 | 0 | `E1E1E1 DEDEDE A02AA0 / A62FA6 FFFFFF FFFFFF` |
| 1920x1080 125% | 2x2 | gui-unaware, regedit, notepad, gui-resize | compensated + square | all 0 | 0 | 0 | 0 | `9C124E A02AA0 A02AA0 / A62FA6 828790 FFFFFF` |
| 1920x1080 150% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated | all 0 | 0 | 756 | 0 | `E0E0E0 A12AA1 A02AA0 / A62FA6 A62FA6 FFFFFF` |
| 1920x1080 150% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | naive | notepad -7/0/-7/-7; explorer -9/0/-9/-9; conhost -9/0/-9/-9; vscode -9/0/-9/-9; win32 -9/0/-9/-9; regedit -9/0/-9/-9 | 83169 | 2370 | 0 | `DB00DB DB00DB DC00DC / DC00DC DB00DB DC00DC` |
| 1920x1080 150% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square | all 0 | 0 | 0 | 0 | `E0E0E0 A02AA0 A02AA0 / A62FA6 A52FA5 FFFFFF` |
| 1920x1080 150% | 3x2 | notepad, explorer, conhost, vscode, win32, regedit | compensated + square + border 757575 | all 0 | 0 | 0 | 0 | `E0E0E0 686868 686868 / 757575 757575 FFFFFF` |
| 1920x1080 150% | 2x2 | gui-unaware, regedit, notepad, gui-resize | compensated + square | gui-unaware 0/0/-1/0 | 0 | 0 | 0 | `9B124E A53465 A02AA0 / 8E488E A52FA5 828790` |

- 1280 / 3 gives edges `0, 427, 853, 1280` (427, 426, 427); 1360 / 3 gives `0, 453, 907, 1360`
  (453, 454, 453); 752 / 2 gives 376. Neighbours used the identical coordinate and met with no gap
  and no overlap.
- "naive" is the control: it must show gaps, and it shows tens of thousands of pixels.
- With rounded corners the only desktop pixels are at the cell corners. With `square` there are none
  at all.
- With `border=none` the classic windows lose their outer pixel: 3,230 gap pixels.
- `gapcheck.py` on the pulled PNG pairs gave the same counts (0 / 326, 44,819 / 2,097, 0 / 0 for the
  three 100% runs).
- With the DPI-unaware window in the grid at 150% its frame ended 1 px short (`0/0/-1/0`) but no
  desktop pixel showed, because that window paints 1 px past its frame.

Screenshots of these runs are in `test/artifacts/` (`tile-*.png`, git-ignored; regenerate with the
commands in `test/README.md`).

## 10. DPI

`inventory.ahk`: a stock AutoHotkey v2.0.30 script's thread has awareness 1 (system aware);
`A_ScreenDPI` was 96, 120 and 144 at the three scales when the script was started after the change.

`dpictx.ahk`: the same window read and moved under three thread contexts. The target frame was
`300,150 900x600` (the frame column shows the window before the move); the error is read back in
physical pixels. Selected windows; all of them are in `data/150pct-live-dpictx.jsonl` and
`data/125pct-dpictx.jsonl`.

| scale | kind | window DPI | thread context | GetWindowRect | DWM frame | insets as computed | error after compensated WinMove l/t/r/b |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 150%, windows opened at 100% | `regedit` | 144 | stock (system aware) | `191,100 918x609` | `200,100 900x600` | `9/0/9/9` | `0/0/0/0` |
| 150%, windows opened at 100% | `regedit` | 144 | unaware | `127,67 612x406` | `200,100 900x600` | `73/33/-361/-227` | `-50/-26/50/26` |
| 150%, windows opened at 100% | `regedit` | 144 | per-monitor v2 | `191,100 918x609` | `200,100 900x600` | `9/0/9/9` | `0/0/0/0` |
| 150%, windows opened at 100% | `vscode` | 144 | stock (system aware) | `193,100 914x607` | `200,100 900x600` | `7/0/7/7` | `0/0/0/0` |
| 150%, windows opened at 100% | `vscode` | 144 | unaware | `129,67 609x405` | `200,100 900x600` | `71/33/-362/-228` | `-51/-26/51/27` |
| 150%, windows opened at 100% | `vscode` | 144 | per-monitor v2 | `193,100 914x607` | `200,100 900x600` | `7/0/7/7` | `0/0/0/0` |
| 150%, windows opened at 100% | `gui-resize` | 96 | stock (system aware) | `189,101 923x611` | `200,101 901x600` | `11/0/11/11` | `-1/0/2/0` |
| 150%, windows opened at 100% | `gui-resize` | 96 | unaware | `126,67 615x407` | `200,101 901x600` | `74/34/-360/-227` | `-50/-24/49/24` |
| 150%, windows opened at 100% | `gui-resize` | 96 | per-monitor v2 | `189,101 923x611` | `200,101 901x600` | `11/0/11/11` | `-1/0/2/0` |
| 150%, windows opened at 100% | `gui-unaware` | 96 | stock (system aware) | `189,101 923x611` | `200,101 901x600` | `11/0/11/11` | `-1/0/2/0` |
| 150%, windows opened at 100% | `gui-unaware` | 96 | unaware | `126,67 615x407` | `200,101 901x600` | `74/34/-360/-227` | `-50/-24/49/24` |
| 150%, windows opened at 100% | `gui-unaware` | 96 | per-monitor v2 | `189,101 923x611` | `200,101 901x600` | `11/0/11/11` | `-1/0/2/0` |
| 125%, windows opened at 125% | `regedit` | 120 | stock (system aware) | `192,100 916x608` | `200,100 900x600` | `8/0/8/8` | `0/0/0/0` |
| 125%, windows opened at 125% | `regedit` | 120 | unaware | `154,80 733x486` | `200,100 900x600` | `46/20/-213/-134` | `-26/-13/26/13` |
| 125%, windows opened at 125% | `regedit` | 120 | per-monitor v2 | `192,100 916x608` | `200,100 900x600` | `8/0/8/8` | `0/0/0/0` |
| 125%, windows opened at 125% | `gui-unaware` | 96 | stock (system aware) | `191,100 918x609` | `200,100 900x600` | `9/0/9/9` | `0/0/0/0` |
| 125%, windows opened at 125% | `gui-unaware` | 96 | unaware | `153,80 734x487` | `200,100 900x600` | `47/20/-213/-133` | `-25/-13/25/13` |
| 125%, windows opened at 125% | `gui-unaware` | 96 | per-monitor v2 | `191,100 918x609` | `200,100 900x600` | `9/0/9/9` | `0/0/0/0` |

- In the unaware context `GetWindowRect` (and `WinGetPos`) return virtualized numbers while the DWM
  frame stays physical. Insets computed from the two are nonsense and the move misses by 25 px at
  125% and 50 px at 150%.
- The stock system-aware context gave the same numbers as per-monitor-v2 here, because the script
  process started after the scale change and there is one monitor. A script that was already running
  when the scale changed, or a second monitor with another scale, puts a system-aware thread in the
  same position as the unaware one. **That case was not measured directly** (one monitor; scripts
  were always started fresh); the AutoHotkey Gui windows that were open during the change did become
  virtualized (window DPI 96 on a 144 DPI monitor).
- Switching the thread context back and forth with `SetThreadDpiAwarenessContext` inside one script
  worked for every call.

Virtualized windows (`probe.ahk lattice`): 12 consecutive coordinates requested for each edge, the
opposite edge fixed; the table lists "got minus asked".

| scale | kind | window DPI | awareness | insets | left edge: got minus asked, 12 consecutive px | top | right | bottom |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 125% fresh | `gui-resize` | 120 | 1 | `8/0/8/8` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 125% fresh | `gui-unaware` | 96 | 0 | `9/0/9/9` | `0 1 0 1 0 0 1 0 1 0 0 1` | `0 0 0 0 0 0 0 0 0 0 0 0` | `2 1 1 1 2 2 1 1 1 2 2 1` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 150% fresh | `gui-unaware` | 96 | 0 | `11/0/11/11` | `1 0 1 1 0 1 1 0 1 1 0 1` | `0 1 0 0 1 0 0 1 0 0 1 0` | `2 1 2 2 1 2 2 1 2 2 1 2` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 150% after live change | `regedit` | 144 | 2 | `9/0/9/9` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 150% after live change | `gui-resize` | 96 | 1 | `11/0/11/11` | `1 0 1 1 0 1 1 0 1 1 0 1` | `0 1 0 0 1 0 0 1 0 0 1 0` | `2 1 2 2 1 2 2 1 2 2 1 2` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 150% after live change | `gui-nocaption-resize` | 96 | 1 | `9/0/9/9` | `0 1 0 0 1 0 0 1 0 0 1 0` | `0 1 0 0 1 0 0 1 0 0 1 0` | `0 1 0 0 1 0 0 1 0 0 1 0` | `0 1 0 0 1 0 0 1 0 0 1 0` |
| 150% after live change | `gui-pmv2` | 144 | 2 | `9/0/9/9` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` | `0 0 0 0 0 0 0 0 0 0 0 0` |
| 150% after live change | `gui-unaware` | 96 | 0 | `11/0/11/11` | `1 0 1 1 0 1 1 0 1 1 0 1` | `0 1 0 0 1 0 0 1 0 0 1 0` | `2 1 2 2 1 2 2 1 2 2 1 2` | `0 0 0 0 0 0 0 0 0 0 0 0` |

- A window at its monitor's DPI (`gui-resize` at 125%, `regedit`, `gui-pmv2`) takes every coordinate.
- A virtualized window does not: it lives on a coarser grid (1.5 physical px per unit at 150%, 1.25
  at 125%). Where its inset is a whole number of physical pixels (`gui-nocaption-resize`: 6 units =
  9 px at 150%) every edge misses one coordinate in three, by 1 px. Where it is not (7 units = 10.5 px;
  read as `11` every time the probe looked) the left edge misses two in three and the right edge
  misses all twelve, by 1 or 2 px: the insets measured before a move do not hold after it.
- `probe.ahk quant` at 150% on the stretched windows: every third width refused (`+1`).
- `probe.ahk move` at 150%: `gui-unaware` missed the left half by `0/0/-1/0` and the floating target
  by `-1/0/1/0`, unchanged after four more passes; at 125% it missed one of four targets by 1 px.
- Section 7: such a window also paints up to 1 px outside its DWM frame.
- How to recognise one: `GetDpiForWindow(hwnd)` is lower than the monitor's DPI
  (`GetAwarenessFromDpiAwarenessContext(GetWindowDpiAwarenessContext(hwnd))` is 0 or 1).

## 11. The leads, one by one

| Lead | Verdict | Evidence |
| --- | --- | --- |
| `WinMove` / `WinGetPos` include invisible borders, about 7 px left, right, bottom at 100%, growing with DPI | **confirmed** | section 1: 7 / 8 / 9 at 100 / 125 / 150% |
| The difference varies per window: Chromium, Electron, packaged apps, borderless, fixed, tool windows | **partly**: Notepad (5), caption-less resizable (6), borderless (0) differ at 100%; fixed, tool, Chromium, Electron, UWP do not. VS Code differed after a live scale change | section 1 |
| It has to be measured per window at snap time | **confirmed** | sections 1 and 10 |
| DPI awareness of the script matters | **confirmed** | section 10 |
| Windows refuse sizes: minimum track sizes | **confirmed** | section 4 |
| Console and terminal windows resize in character cells | **refuted** here | section 5 |
| Apps re-layout a moment later | **not observed** in 24 kinds | section 6 |
| A move, re-measure, correct loop is needed | **refuted** for normal windows (pass 1 exact or never), **useful only** for virtualized windows, where it still cannot always succeed | sections 3 and 10 |
| Maximized, minimized, snap-arranged windows need restoring first | maximized and minimized: **confirmed** (their insets and rects are different). Arranged: a move works without restoring, but the state sticks | section 2 |
| Desktop and taskbar must never be snapped | their windows here: `Progman` (`0,0 1280x800`, the desktop) and `Shell_TrayWnd` (the taskbar). Which window is active after a click on the desktop was **not measured** | `inventory.ahk windows` |
| Windows 11 rounds corners and the desktop shows through at junctions | **confirmed**: 326 px in a 3x2 grid at 100% | section 9 |
| Windows squares the corners of its own snapped windows | **confirmed** | sections 2 and 7 |
| `DWMWA_WINDOW_CORNER_PREFERENCE` works on another process's window | **confirmed** | section 8 |
| The active window's shadow falls on neighbours | **confirmed**, and it is why the gap test needs two backdrop colours | sections 7 to 9 |
| Shared cell edges `round(i * W / n)` | **confirmed**: 0 gap, 0 overlap at widths 1280 and 1360 | section 9 |

## 12. Is an AutoHotkey fork needed?

No. Nothing measured here needed more than stock v2.0.30:

| Need | Stock call |
| --- | --- |
| visible frame | `DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", rect, "uint", 16)` |
| physical coordinates | `DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")` |
| exact move | `WinMove` (or `SetWindowPos`) with the measured insets |
| arranged state | `DllCall("IsWindowArranged", "ptr", hwnd)`, `WinRestore`, `SetWindowPlacement` |
| square corners, opaque border | `DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 33 or 34, "int*", value, "uint", 4)` |
| work area | `MonitorGetWorkArea` or `GetMonitorInfoW` |

If a fork were made anyway, the change that would matter is making `WinMove` and `WinGetPos` speak
"frame" instead of "rect", or making the interpreter per-monitor DPI aware. Either would also change,
for every script run with that build: `WinGetPos`/`WinMove` results that existing scripts and
libraries add their own 7 px corrections to; everything positioned relative to a window's rect
(`CoordMode "Window"` for mouse, pixel, caret and tooltip coordinates); `Gui.Move`, `Gui.GetPos` and
`Gui.Show` coordinates; and, for DPI awareness, `A_ScreenDPI`, Gui `+DPIScale` scaling and the size of
every existing Gui. The AutoHotkey C++ source was **not inspected** in this run, so which functions
share code with `WinMove` is not established here.

## 13. Not measured

- More than one monitor; monitors with different scales; negative coordinates; a taskbar on another
  edge or set to auto-hide.
- A non-elevated script (everything on the VM is elevated), and elevated target windows seen from it.
- Chrome, Firefox, Office, Qt, Java, WPF apps, games, frameless Electron apps other than VS Code.
- Dark theme, accent-coloured borders, high contrast.
- Windows 10.
- `WinMove` on a window that is still maximized or minimized.
- On-screen animation time; hung or busy apps.
- A work area with an odd width or height (no display mode offered one).
- Scales above 150%.
- `winvm screenshot` at other resolutions and scales than 1280x800, 100%.
- Windows arranged by Snap Layouts (Win+Z) or by dragging to an edge (only Win+Left was used).
- Legacy console mode; interactive drag-resizing of consoles.
- Whether an app later overrides a corner preference or border colour set from outside.
- A resident script that lives through a scale change (section 10).
- The 100% `move`, `minmax`, `quant`, `settle` and `states` runs were made before `ForceEffectMode`
  was turned on (square-corner DWM); the insets were re-read afterwards and were identical, the
  other runs were not repeated.

## 14. Reproducing

```bash
winvm up
test/vm.sh run apps.ahk open
TIMEOUT=900 test/vm.sh run probe.ahk move      > docs/research/data/100pct-move.jsonl
TIMEOUT=600 test/vm.sh run pixelcheck.ahk      > docs/research/data/100pct-pixels-floating.jsonl
test/vm.sh run tile.ahk 3x2 notepad explorer conhost vscode win32 regedit square name=3x2-square
test/vm.sh run apps.ahk close
```

Scripts, the screenshot method and the traps: [`test/README.md`](../../test/README.md).
Data files are named `<scale or mode>-<test>.jsonl`; `150pct-live-*` are the runs made right after the
scale was changed with the windows still open.
