# Layout picker: design

Written 2026-11-12 for stock AutoHotkey v2.0 (v2.0.30 on the test VM), on top of the snapping library
specified in [`design.md`](design.md). This is the build specification of the click-to-snap picker.

**Status: design only.** The design stage had no VM. Nothing below was measured; every size, colour and
time is a specification or a target. The four points that only a measurement can settle are in
section 11, each with the rule the builder follows once the number is known.

In short:

- **Ctrl+Win+Alt+Space** opens a 496 x 400 DIP panel centred on the monitor of the window you were in.
- First screen: 13 common layouts as thumbnails, five per row, then three grid tiles (quarters, sixths,
  row thirds). One click on a layout snaps. A grid tile opens that grid large; a click on a cell snaps.
- Mouse or keyboard. Esc, the same key again, or a click elsewhere closes. The panel closes after a snap.
- Tiles are generated from `Snap.Layouts`; a seven-row group table in the library says what is common.
- One window, drawn with GDI rectangles in physical pixels, created at script start.
- A pick is the library's ordinary snap on the remembered window: same pixels, under 400 ms.

Words from `design.md` are used unchanged: **frame**, **cell**, **work area**. New words:

- **panel**: the picker window.
- **target**: the window the picker will snap. Never the panel itself.
- **tile**: one clickable box on the first screen. A **layout tile** snaps; a **grid tile** opens a grid.
- **thumbnail**: the miniature screen drawn inside a tile.
- **grid screen**: the second screen, one large miniature screen whose cells are clickable.
- **item**: anything clickable (layout tile, grid tile, cell, Back).
- **current item**: the one item under the mouse or chosen with the keyboard. There is at most one.
- **DIP**: 1/96 inch. `S(d) := Round(d * dpi / 96)`, at least 1, is the pixel size of `d` DIP on the
  panel's monitor (`Round` is AutoHotkey's: halves round away from zero).

## 1. What Dan asked for

> Create a GUI that someone can select the way they want their window snapped. Should be a grid of
> options. First options should be common ones. Weird things like 1/6ths, should require you to first
> click on the option that shows a grid of six that you want - and then again for where to snap the
> window to. Make your own assumptions on how this will look.

The assumptions already told to Dan are all kept. Three refinements, with the reason:

| Assumption as told | In this design | Why |
| --- | --- | --- |
| Common layouts first: halves, column thirds, 25 / 50 / 25, two-thirds, whole work area | Same 13 layouts. Order: four halves and the whole work area; three thirds and two two-thirds; 25 / 50 / 25 | Five tiles per row, and each row is then one family |
| Grid tiles: sixths, quarters, row thirds | Order quarters, sixths, row thirds | Common first holds inside this row too |
| Esc or clicking away closes | Also: the picker key again closes; a direct snap key (Ctrl+Win+Alt+Left and the others) pressed while the panel is open snaps the target and closes the panel | Otherwise that key would try to snap the panel and show "this window has no frame to snap" |

## 2. What the user sees

One fixed-size panel, centred on the work area of the target's monitor. It has two screens of the same
size, so switching never moves or resizes it. No title bar. Flat rectangles, one accent colour, Segoe UI.

### 2.1 First screen

`#` = where the window goes (solid). `.` = the rest of the miniature screen. Letters = the cells of a
grid tile (soft colour, every cell the same). Tiles have no label under them; the label of the current
item is in the footer.

```
+------------------------------------------------------------------------------+
|                                                                              |
|  Snap window   Untitled - Notepad                                            |
|                                                                              |
|  ######......   ......######   ############   ............   ############    |
|  ######......   ......######   ############   ............   ############    |
|  ######......   ......######   ############   ............   ############    |
|  ######......   ......######   ............   ############   ############    |
|  ######......   ......######   ............   ############   ############    |
|  ######......   ......######   ............   ############   ############    |
|                                                                              |
|  ####........   ....####....   ........####   ########....   ....########    |
|  ####........   ....####....   ........####   ########....   ....########    |
|  ####........   ....####....   ........####   ########....   ....########    |
|  ####........   ....####....   ........####   ########....   ....########    |
|  ####........   ....####....   ........####   ########....   ....########    |
|  ####........   ....####....   ........####   ########....   ....########    |
|                                                                              |
|  ###.........   ...######...   .........###                                  |
|  ###.........   ...######...   .........###                                  |
|  ###.........   ...######...   .........###                                  |
|  ###.........   ...######...   .........###                                  |
|  ###.........   ...######...   .........###                                  |
|  ###.........   ...######...   .........###                                  |
|  --------------------------------------------------------------------------  |
|  More grids: pick a grid, then a cell                                        |
|  aaaaaabbbbbb   aaaabbbbcccc   aaaaaaaaaaaa                                  |
|  aaaaaabbbbbb   aaaabbbbcccc   aaaaaaaaaaaa                                  |
|  aaaaaabbbbbb   aaaabbbbcccc   bbbbbbbbbbbb                                  |
|  ccccccdddddd   ddddeeeeffff   bbbbbbbbbbbb                                  |
|  ccccccdddddd   ddddeeeeffff   cccccccccccc                                  |
|  ccccccdddddd   ddddeeeeffff   cccccccccccc                                  |
|  --------------------------------------------------------------------------  |
|  Left two-thirds   Ctrl+Win+Alt+E                                Esc: close  |
+------------------------------------------------------------------------------+
```

Tile order with the layout table as it is today (16 tiles, five per row):

| Row | Column 1 | Column 2 | Column 3 | Column 4 | Column 5 |
| --- | --- | --- | --- | --- | --- |
| 1 | `LeftHalf` | `RightHalf` | `TopHalf` | `BottomHalf` | `Full` |
| 2 | `LeftThird` | `CenterThird` | `RightThird` | `LeftTwoThirds` | `RightTwoThirds` |
| 3 | `LeftFourth` | `CenterHalf` | `RightFourth` | | |
| grids | Quarters, 2 x 2 | Sixths, 3 x 2 | Row thirds, 1 x 3 | | |

### 2.2 Grid screen

Reached by clicking a grid tile. Every cell is clickable and carries its label. The current cell is
solid accent (`#` below), the others soft.

Quarters and Sixths (no extra tiles; the large grid is 464 x 290 DIP):

```
+------------------------------------------------------------------------------+
|                                                                              |
|  [<- Back]  Sixths   Untitled - Notepad                                      |
|                                                                              |
|  +------------------------+------------------------+-----------------------+ |
|  |                        |                        |                       | |
|  |                        |                        |                       | |
|  |     Top-left sixth     |    Top-centre sixth    |    Top-right sixth    | |
|  |                        |                        |                       | |
|  |                        |                        |                       | |
|  +------------------------+------------------------+-----------------------+ |
|  |                        |########################|                       | |
|  |                        |########################|                       | |
|  |   Bottom-left sixth    |##Bottom-centre sixth###|  Bottom-right sixth   | |
|  |                        |########################|                       | |
|  |                        |########################|                       | |
|  +------------------------+------------------------+-----------------------+ |
|                                                                              |
|  --------------------------------------------------------------------------  |
|  Bottom-centre sixth   Ctrl+Win+Alt+,         Backspace: back    Esc: close  |
+------------------------------------------------------------------------------+
```

Row thirds (the group also holds two layouts that span cells, so the large grid is 352 x 220 DIP and
the spans sit under it as ordinary layout tiles):

```
+------------------------------------------------------------------------------+
|                                                                              |
|  [<- Back]  Row thirds   Untitled - Notepad                                  |
|                                                                              |
|            +------------------------------------------------------+          |
|            |                      Top third                       |          |
|            +------------------------------------------------------+          |
|            |                     Middle third                     |          |
|            +------------------------------------------------------+          |
|            |                     Bottom third                     |          |
|            +------------------------------------------------------+          |
|                                                                              |
|                         ############   ............                          |
|                         ############   ############                          |
|                         ............   ############                          |
|                                                                              |
|  --------------------------------------------------------------------------  |
|  Click a cell                                 Backspace: back    Esc: close  |
+------------------------------------------------------------------------------+
```

### 2.3 Sizes

All in DIP; a pixel size is `S(value)`. Positions are built by **adding scaled sizes**, never by scaling
a position, so every tile and every gap has the same pixel size.

| Name | DIP | What |
| --- | --- | --- |
| `PAD` | 16 | panel edge to content, left, right and top |
| `HEAD_H` | 24 | header line |
| `HEAD_GAP` | 12 | header to first tile row |
| `TILE_W` x `TILE_H` | 88 x 60 | a tile: the hit area and the hover background |
| `TILE_GAP` | 6 | between tiles, both directions |
| `THUMB_W` x `THUMB_H` | 64 x 40 | the thumbnail (16:10), centred in its tile: left offset `(S(88) - S(64)) // 2`, top offset `(S(60) - S(40)) // 2` |
| `LINE` | 1 | thumbnail outline, thumbnail grid lines, dividers |
| `RING` | 2 | keyboard focus ring |
| `SEC_GAP` | 10 | above and below the section divider |
| `SEC_LABEL_H` | 16 | the "More grids" line |
| `SEC_LABEL_GAP` | 6 | that line to the grid tiles |
| `FOOT_GAP` | 12 | last tile row to the footer divider |
| `FOOT_PAD` | 8 | footer divider to footer text |
| `FOOT_H` | 20 | footer line |
| `PAD_BOTTOM` | 12 | footer text to panel edge |
| `COLS` | 5 | tiles per row (a count, not a size) |
| `BIG_W` x `BIG_H` | 464 x 290 | large grid when the grid has no extra tiles; width is `Min(S(464), content width)` |
| `MID_W` x `MID_H` | 352 x 220 | large grid when it has extra tiles |
| `EXTRA_GAP` | 15 | large grid to the row of extra tiles |
| `BACK_W` | 68 | Back button, `HEAD_H` high |
| `TITLE_GAP` | 10 | between the pieces of header text |
| `HINT_GAP` | 12 | footer label to its key hint |
| `CELL_PAD` | 6 | text inset inside a large cell |

Content width = `5 * S(88) + 4 * S(6)`. Panel width = `2 * S(16)` + content width.

Vertical stack of the first screen, top to bottom, each a scaled size: `PAD`, `HEAD_H`, `HEAD_GAP`,
layout-tile rows (`rows * TILE_H + (rows - 1) * TILE_GAP`), `SEC_GAP`, `LINE` (divider), `SEC_GAP`,
`SEC_LABEL_H`, `SEC_LABEL_GAP`, grid-tile rows, `FOOT_GAP`, `LINE` (divider), `FOOT_PAD`, `FOOT_H`,
`PAD_BOTTOM`. The panel height is that sum. Rows = `Ceil(count / 5)`.

The **content area** of the grid screen is everything between `HEAD_GAP` and `FOOT_GAP`. The large grid
sits at its top, centred horizontally: `x = PAD + (content width - grid width) // 2`. Extra tiles form
one centred row `EXTRA_GAP` below it (five per row if there are ever more than five). If a later table
makes the first screen shorter than a grid screen needs, the panel height is the larger of the two.

With today's table (13 layout tiles, 3 grid tiles) this gives, in pixels, panel-relative:

| | 100% (96 DPI) | 125% (120) | 150% (144) |
| --- | --- | --- | --- |
| Panel | 496 x 400 | 622 x 502 | 744 x 601 |
| Tile, gap, pitch | 88 x 60, 6, 94 x 66 | 110 x 75, 8, 118 x 83 | 132 x 90, 9, 141 x 99 |
| First layout tile at | 16, 52 | 20, 65 | 24, 78 |
| First grid tile at | 16, 287 | 20, 361 | 24, 431 |
| Thumbnail in tile at, size | +12, +10, 64 x 40 | +15, +12, 80 x 50 | +18, +15, 96 x 60 |
| Thumbnail interior (inside the outline) | 62 x 38 | 78 x 48 | 92 x 56 |
| `S(LINE)`, `S(RING)` | 1, 2 | 1, 3 | 2, 3 |
| Section divider y, label y | 254, 265 | 319, 333 | 381, 398 |
| Footer divider y, footer text y, height | 359, 368, 20 | 451, 462, 25 | 539, 553, 30 |
| Content area height | 295 | 371 | 443 |
| Large grid, no extras: at, size | 16, 52, 464 x 290 | 21, 65, 580 x 363 | 24, 78, 696 x 435 |
| Large grid, extras: at, size | 72, 52, 352 x 220 | 91, 65, 440 x 275 | 108, 78, 528 x 330 |
| Two extra tiles: first at | 157, 287 | 197, 359 | 235, 431 |
| Panel on screen | D1 `392,176`; D2 `432,160`; D5 `422,196` | D3 `649,259` | D4 `588,203` |

(D1 to D5 are the displays of `design.md` section 11.) Panel position: `x = work.l + (work.w - panelW) // 2`,
`y = work.t + (work.h - panelH) // 2`, then never left of `work.l` or above `work.t`.

### 2.4 Thumbnails

Outline: a `S(LINE)` ring in `thumbBorder` around the `THUMB_W` x `THUMB_H` box. **Interior** `I` = the
box inset by `S(LINE)`, filled `thumbBg`. Every cell rectangle inside a thumbnail is
`Snap.CellRect(I, cols, rows, col, row, colSpan, rowSpan)`: the library's own arithmetic with the
interior as the work area. The picture is therefore the snap, scaled, by construction.

- **Layout tile.** Grid lines of the layout's own grid: for each inner edge `x = Snap.EdgeAt(I.l, I.w,
  cols, i)`, a vertical line `[x, x + S(LINE))` in `thumbLine`; the same for rows. Then the target cell,
  exactly its rectangle, filled `zone`; `accent` while the tile is the current item. The fill is flush
  with the interior edges and covers the lines it spans (the two columns of `CenterHalf`).
- **Grid tile.** The whole interior filled `zoneSoft` (`accentSoft` while current), then the same grid
  lines in `thumbBg`. It reads as blocks, none of them chosen.
- **Large grid.** Outline and interior `J` as above, at large size. Each cell
  `Snap.CellRect(J, cols, rows, c, r)` filled `zoneSoft`; the current cell `accent`. Separators in
  `thumbBg`, `2 * S(LINE)` wide, from `edge - S(LINE)` to `edge + S(LINE)`, drawn last. Label centred in
  the cell inset by `S(CELL_PAD)`, one line, ellipsis if too long, `onSoft` (`onAccent` on the current
  cell); no label when the cell is narrower than `S(72)` or lower than `S(24)`.

Solid = where the window goes. Soft = a choice not yet made. The same two meanings on both screens.

### 2.5 States of an item

| State | Tile background (`TILE_W` x `TILE_H`) | Thumbnail target | Extra |
| --- | --- | --- | --- |
| idle | none (`panelBg`) | `zone` (grid tile: `zoneSoft`) | |
| current by mouse (hover) | `tileHover` | `accent` (grid tile: `accentSoft`) | footer shows its label |
| pressed (left button down on it) | `tilePressed` | `accent` / `accentSoft` | |
| current by keyboard | `tileHover` | `accent` / `accentSoft` | `S(RING)` ring in `focus` along the inside edge of the tile; footer shows its label |
| large cell, idle / current | no tile background | `zoneSoft` / `accent` | by keyboard: `S(RING)` ring in `focus` along the inside edge of the cell |
| Back, idle / hover / pressed | none / `tileHover` / `tilePressed` | | never current by keyboard (Backspace) |

### 2.6 Text

Two fonts, both face `Segoe UI`, `CreateFontW` with `lfQuality` 5 (ClearType), height in pixels as a
negative `lfHeight`: **body** `-S(12)` weight 400, **title** `-S(15)` weight 600. All text is one line,
`DT_NOPREFIX`, with `DT_END_ELLIPSIS` where it can be too long, and vertically centred in its rectangle,
except in the header: there the title is centred in the `HEAD_H` line and every other header text (Back's
label, the target's title) stands on the **title's baseline** (`header.t + (HEAD_H px - title tmHeight) // 2
+ title tmAscent`; a text's top is that baseline minus its own font's `tmAscent`). Centring each text on its
own put the smaller body text 2 px (100%) to 3 px (150%) higher than the title (picker round 1 verifier).

| Where | Text | Font, colour |
| --- | --- | --- |
| Window title (never visible; for scripts) | `Snap picker` | |
| Header, first screen | `Snap window` | title, `text` |
| Header, grid screen, after Back and `S(TITLE_GAP)` | the group name (`Sixths`); when one group has several grids, `Sixths (3 x 2)` | title, `text` |
| Header, `S(TITLE_GAP)` after the title, up to the right content edge | the target's title (`WinGetTitle`; if empty, its process name) | body, `text2`, ellipsis |
| Back button | `Chr(0x2190) " Back"`, centred | body, `text` |
| Section line | `More grids: pick a grid, then a cell` | body, `text2` |
| Footer left, no current item | first screen `Click where the window should go`; grid screen `Click a cell` | body, `text2` |
| Footer left, current layout tile or cell | the layout's `label`; then `S(HINT_GAP)` and its direct key, e.g. `Ctrl+Win+Alt+E`, if it has one | label body `text`; key body `text2` |
| Footer left, current cell with no row in the table | `Column 2, row 3` | body, `text` |
| Footer left, current grid tile | the group name; then `S(HINT_GAP)` and `3 x 2 grid, click to open` | body `text`; body `text2` |
| Footer right, right-aligned | first screen `Esc: close`; grid screen `Backspace: back    Esc: close` | body, `text2` |

The direct key comes from the hotkey table (section 8, `SnapPickerBind`), so the picker teaches the
keys it replaces. Modifier symbols are spelled out in the order written (`^` Ctrl, `#` Win, `!` Alt,
`+` Shift), joined by `+`; a one-character key is upper-cased, others are shown as written.

### 2.7 Colours

A fixed palette, light and dark, chosen by Windows' **app** theme: registry
`HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`, value `AppsUseLightTheme`
(1 or missing = light, 0 = dark), read at every opening. `SnapPicker.Theme := "light"` or `"dark"`
forces one (`"auto"` is the default). The Windows accent colour is not used: a fixed palette is
legible whatever accent the user picked, and exact colours are what the tests check.

| Token | Light | Dark | Used for |
| --- | --- | --- | --- |
| `panelBg` | `F3F3F3` | `202020` | panel |
| `panelBorder` | `BDBDBD` | `484848` | panel edge |
| `text` | `1A1A1A` | `FFFFFF` | titles, labels |
| `text2` | `5C5C5C` | `B8B8B8` | hints, target title |
| `divider` | `DDDDDD` | `383838` | the two divider lines |
| `tileHover` | `E5E5E5` | `2D2D2D` | current tile background |
| `tilePressed` | `D6D6D6` | `3B3B3B` | pressed tile background |
| `focus` | `1A1A1A` | `FFFFFF` | keyboard focus ring |
| `thumbBg` | `FFFFFF` | `0F0F0F` | miniature screen, separators |
| `thumbBorder` | `8C8C8C` | `7A7A7A` | miniature screen outline |
| `thumbLine` | `D4D4D4` | `3A3A3A` | grid lines in a layout tile |
| `zone` | `66727F` | `A9B4C0` | target area, idle |
| `zoneSoft` | `C5CDD6` | `4B5560` | choice cells, idle |
| `accent` | `0F6CBD` | `60CDFF` | target area of the current item |
| `accentSoft` | `A6CCEE` | `2C6E8E` | cells of the current grid tile |
| `onAccent` | `FFFFFF` | `000000` | label on `accent` |
| `onSoft` | `1A1A1A` | `FFFFFF` | label on `zoneSoft` |

Every shape is a filled rectangle in exactly one of these colours. Only text has blended pixels.

### 2.8 The window

`Gui("+AlwaysOnTop -Caption +ToolWindow -SysMenu -MinimizeBox -DPIScale", "Snap picker")`, created
once, never destroyed, no controls, `BackColor` = `panelBg`. No taskbar button, not in Alt+Tab.
`DwmSetWindowAttribute(hwnd, 3, 1)` once (no open or close transition).

Edge of the panel, two variants; section 11 check A says which one ships:

- **Square (the default).** The outermost `S(LINE)` ring of the bitmap is drawn in `panelBorder`.
  Corner preference attribute 33 = 1. No shadow.
- **Round.** Attribute 33 = 2 (Windows rounds the corners and antialiases them) and attribute 34 =
  `panelBorder` as a COLORREF (Windows draws the edge). The ring is then not drawn by the picker.

## 3. Where the tiles come from

Everything on both screens is generated from `Snap.Layouts` plus one new small table beside it. The
picker contains no layout name and no group name.

New in `lib/snap.ahk`, directly under `LayoutRows`:

```ahk
; The groups in the order the picker shows them. "tiles": every layout of the group is its own tile on
; the first screen (the common ones). "grid": the group is one tile that opens its grid (two clicks).
; A group missing here is appended as "grid".
static GroupRows := [
    ["Halves",        "tiles"],
    ["Full",          "tiles"],
    ["Column thirds", "tiles"],
    ["Centre half",   "tiles"],
    ["Quarters",      "grid"],
    ["Sixths",        "grid"],
    ["Row thirds",    "grid"],
]
static Groups := []              ; the rows above as objects {name, picker}
```

"Common first" is this table: its order is the order on screen, and `"tiles"` or `"grid"` says whether a
family costs one click or two. Moving quarters to the first screen is one word.

The model, rebuilt whenever the panel is laid out (`SnapPicker.Model()`):

1. Take the groups of `Snap.Groups` in order, then any group name that occurs in `Snap.Layouts` but not
   there, as `"grid"`, in table order.
2. A `"tiles"` group adds each of its layouts, in table order, to the **layout tiles**.
3. A `"grid"` group adds one **grid tile** per distinct `cols x rows` among its layouts, in order of
   first appearance. The grid tile owns: every cell of that grid (all `cols * rows` of them, whether or
   not the table has a row for the cell), and as **extra tiles** the group's layouts on that grid whose
   span is not 1 x 1 (`TopTwoThirds`, `BottomTwoThirds`).
4. A cell's label and key hint come from the table row with the same grid, cell and a 1 x 1 span, if
   there is one.
5. First screen: layout tiles flow five per row; then the section line; then grid tiles five per row.

With today's table: 13 layout tiles, 3 grid tiles, 4 + 6 + 3 cells and 2 extra tiles. 13 + 13 + 2 = 28:
every layout is reachable exactly once. A new row in `LayoutRows` appears by itself: in a `"tiles"`
group as one more tile, in a `"grid"` group as a labelled cell or an extra tile, in a new group as a
new grid tile at the end.

Every pick calls `Snap.ToCell(cols, rows, col, row, colSpan, rowSpan, target)` with the numbers of the
item, so a cell without a table row snaps like any other.

## 4. How it is drawn

**Technique: one window, owner-drawn with GDI into an off-screen bitmap, copied to the window with
`BitBlt`.** No child controls.

Why not plain controls as coloured rectangles: the first screen alone would be about 90 controls;
overlapping static controls repaint in an undefined order; changing a control's colour for hover
flickers; a focus ring and a two-screen swap mean hiding and showing dozens of controls; and AutoHotkey
scales control positions by the system DPI, which is the wrong number on a second monitor or after a
scale change. One bitmap has none of these problems and is redrawn in full in a few milliseconds.

**Crisp at every scale.**

- The window is created inside `Win32.EnterPhysical()` (per-monitor-v2 thread context), with
  `-DPIScale`. Windows therefore never bitmap-stretches it, and AutoHotkey never scales it. (The same
  way `test/apps.ahk` makes its `gui-pmv2` window.) `research/borders.md` advised creating library GUIs
  system-aware so AutoHotkey scales them; this picker does not, because a system-aware window is
  blurred on any monitor whose scale differs from the scale at script start, and the picker lays itself
  out anyway.
- At every opening: `dpi := Win32.MonitorDpi(target's monitor)`, read inside the physical context. All
  geometry is `S()` of the DIP table, in whole pixels. If `dpi`, the theme or the model differs from the
  last opening, the fonts and the bitmap are rebuilt (`CreateCompatibleBitmap` of the screen DC at panel
  size).
- Only `FillRect` and `DrawTextW`. Colour through `SetDCBrushColor` and the stock `DC_BRUSH`
  (`GetStockObject(18)`), so there are no brushes to manage. No rounded shapes, no lines at fractional
  positions, nothing antialiased except text.
- Every function of the picker that touches a window, the cursor or a monitor runs inside
  `Win32.EnterPhysical()` / `LeavePhysical()`, like the library's own entry points.

**Painting.** `Render()` draws the whole current screen into the bitmap (state included) and
`Present()` copies it: `GetDC(hwnd)`, `BitBlt`, `ReleaseDC`. Every state change is `Render()` then
`Present()`; nothing is cached per tile. `OnMessage(0x000F)` (`WM_PAINT`): `BeginPaint`, `BitBlt` of the
update rectangle, `EndPaint`, return 0. `OnMessage(0x0014)` (`WM_ERASEBKGND`): return 1. Every handler
returns nothing (default processing) for any window other than the panel.

**Appears instantly.** `SnapPicker.Init()` runs at script start (from `SnapPickerBind`): it creates the
hidden window, the fonts and the bitmap for the primary monitor and renders once. Opening is then: read
the theme, compare DPI, read the target's title, `Render()`, one `SetWindowPos`, `ShowWindow`, activate,
`Present()`. No `Gui.Show`, no `WinMove`, no `Sleep`.

## 5. Behaviour

### 5.1 Opening

`SnapPicker.Toggle()` is the hotkey's function; `SnapPicker.Open(win := "A")` does the work.

1. If the panel is open: close it with reason `hotkey` (section 5.5) and stop.
2. `hwnd :=` the foreground window (`GetForegroundWindow`), or the given window. `why :=
   Snap.Eligibility(hwnd)`.
3. If `why != ""`: the panel does **not** open. Unless `Snap.Notify = "off"`, a tooltip (number 19,
   1.5 s): `Snap picker: this window has no frame to snap` for `no-frame`; `Snap picker: click a window
   first` for every other reason (desktop, taskbar, Start, nothing active). Log `refuse`. Stop.
4. `SnapPicker.Target := hwnd`. It is an integer handle held in a static property; nothing about the
   target is looked up by title or by "active window" after this point.
5. Monitor = `Win32.MonitorOfWindow(hwnd)`; its work area and DPI. Lay out, render, position the panel
   centred on that work area (section 2.3), `SetWindowPos` with `SWP_NOZORDER | SWP_NOACTIVATE`; read
   the rect back and repeat once if the size is not what was asked.
6. Start state: first screen, no current item, cursor position remembered as `openPt`.
7. `ShowWindow(panel, 4)` (`SW_SHOWNOACTIVATE`), `SetForegroundWindow(panel)`. If the panel is not the
   foreground window afterwards: `SetWinDelay(-1)`, `WinActivate(panel)`. If it still is not: hide it,
   tooltip `Snap picker: could not take the keyboard focus`, log `close` / `nofocus`, stop.
8. `Present()`. Log `open` with the elapsed time from step 1 and which activation worked (`direct` or
   `fallback`).

The target keeps its place, size and state while the panel is open. It only loses the focus.

**Which monitor.** The panel opens on the target's monitor, and the snap happens on the monitor the
target is on when the item is picked (`monitor := 0` in `Snap.ToCell`). They are the same monitor
unless something moved the target in between.

### 5.2 Mouse

- `WM_MOUSEMOVE`: ignored while the cursor's screen position equals `openPt` (a panel that opens under
  a resting cursor highlights nothing). Otherwise hit-test: over an item, it becomes the current item
  "by mouse"; over no item, the current item is cleared if it was "by mouse" and kept if it was "by
  keyboard". Ask for `WM_MOUSELEAVE` (`TrackMouseEvent`); on leave, clear a "by mouse" current item.
- Hit areas: a tile is its whole `TILE_W` x `TILE_H` box; a large cell is its cell rectangle (the
  separators belong to the cell they fall in, so the large grid has no dead pixel); Back is its box.
- `WM_LBUTTONDOWN` (and `WM_LBUTTONDBLCLK`, treated the same): the item under the cursor becomes
  current and pressed; `SetCapture`. Exception, the double-click guard: a button-down that arrives
  within `GetDoubleClickTime()` after a screen switch made by a click, and within `S(4)` pixels of that
  click on both axes, is ignored. So a double-click on a grid tile opens the grid and does not also snap.
- `WM_LBUTTONUP`: `ReleaseCapture`. If the cursor is over the pressed item, the item is **activated**;
  otherwise nothing.
- A click on the panel but on no item does nothing. Other mouse buttons and the wheel do nothing.
- Mouse coordinates are the signed low and high words of `lParam` (client pixels; section 11 check B).

Activating an item:

| Item | What happens |
| --- | --- |
| layout tile, extra tile, cell | the target is snapped (section 5.4) and the panel closes |
| grid tile | the grid screen of that grid replaces the first screen |
| Back | the first screen replaces the grid screen |

After a screen switch made with the mouse, the current item is whatever is under the cursor now. After
one made with the keyboard, it is the grid's cell 1,1 (going in) or the grid tile it came from (going
back), "by keyboard".

### 5.3 Keyboard

`OnMessage(0x0100)` (`WM_KEYDOWN`), return 0 for every key (nothing beeps, nothing reaches a default
handler). Auto-repeat is allowed for the arrow keys and Tab.

| Key | Effect |
| --- | --- |
| Left, Right | previous / next item in the same row; stops at the row's ends |
| Up, Down | the item in the same column of the row above / below, or that row's last item if the row is shorter; stops at the top and bottom |
| any arrow, Tab or Home while there is no current item | the first item becomes current (End: the last); nothing else moves |
| Tab, Shift+Tab | next / previous item in reading order, wrapping around |
| Home, End | first / last item |
| Enter, Space | activate the current item; nothing if there is none |
| Backspace | grid screen: back to the first screen. First screen: nothing |
| Esc | close (reason `esc`) |

Rows for arrow keys. First screen: the layout-tile rows, then the grid-tile rows, as one stack. Grid
screen: the rows of the large grid, then the row of extra tiles; Down from cell `c` of the last grid row
goes to extra tile `Min(c, count)`, Up from extra tile `k` goes to cell `Min(k, cols)` of the last grid
row. Reading order on the grid screen: cells row by row, then extra tiles. Back is not in it.

While Ctrl, Win and Alt are still held from opening, a key is not a panel key but a hotkey: an arrow
is then the direct snap key (section 5.7) and Space is the picker key (section 5.6).

Any key that moves the current item makes it "by keyboard" (focus ring). The next real mouse movement
over an item takes it back "by mouse".

Alt: `OnMessage(0x0104)` (`WM_SYSKEYDOWN`) returns 0, except Alt+F4, which closes (reason `esc`);
`OnMessage(0x0112)` (`WM_SYSCOMMAND`) returns 0 for `SC_KEYMENU` (`wParam & 0xFFF0 = 0xF100`). The
picker opens with Ctrl, Win and Alt still held; their releases reach the panel and must do nothing.

### 5.4 Snapping from the picker

On activation of a layout tile, extra tile or cell, with `t0` taken at the entry of the mouse or key
handler:

1. `closing := true` (the deactivation that follows is not a click-away).
2. If the target no longer exists (`Win32.IsWindow`): hide the panel, tooltip `Snap picker: that window
   has closed`, log `close` / `gone`, stop.
3. `SetForegroundWindow(target)`, then `ShowWindow(panel, 0)`. The panel is off the screen before the
   target moves.
4. `res := Snap.ToCell(cols, rows, col, row, colSpan, rowSpan, target)`. This is the library's ordinary
   path: same eligibility, same placement, same re-check, same `Snap.Last`, same tooltips for
   `size-limit`, `refused` and the rest. Because the target is already the foreground window, the
   library's Alt masking (`Snap.MaskAlt`) sees the same situation as for a hotkey.
5. `SnapPicker.Last := {id, by, ms: now - t0, handMs: time of steps 1 to 3, res}`; log `pick`. If
   `ms >= Snap.BudgetMs` and `res.miss` is false, tooltip `Snap took N ms`.

The panel **closes after one snap**. The target ends as the active window, as after a hotkey.

### 5.5 Closing

| Reason | Trigger | Focus afterwards |
| --- | --- | --- |
| `pick` | an item was activated (5.4) | the target |
| `esc` | Esc, Alt+F4, the Gui's `Close` and `Escape` events | the target, if it still exists (`SetForegroundWindow` before hiding) |
| `hotkey` | the picker key while open | the target, the same way |
| `away` | `WM_ACTIVATE` with the low word of `wParam` = 0 while open and not `closing`: the user clicked another window, pressed Win, switched with Alt+Tab | wherever the user went; the picker does not touch it |
| `redirect` | a snap aimed at the panel (5.7) | the target |
| `display` | `WM_DISPLAYCHANGE` (0x007E) or `WM_DPICHANGED` (0x02E0) while open | not touched |
| `gone` | the target was closed before the pick | not touched |

Closing is always: mark closed, `ReleaseCapture` if held, the focus step of the table, `ShowWindow(panel,
0)`, log `close` with the reason. A snap is never made by any reason except `pick` and `redirect`.

**The closed panel never keeps the keyboard focus.** Closed, the panel is parked off the screen but still a
shown window (section 13), and Windows can hand it the focus: the Start menu, when it closes, gives the focus
back to the window that was active when it opened (the panel, when Win was pressed with the panel open), and
minimizing the last shown window activates the next shown one (the parked panel instead of the taskbar or
desktop). The panel watches for that (`WM_ACTIVATE` and `EVENT_SYSTEM_FOREGROUND` naming the panel while it
is closed) and at once gives the focus to the target if it is still a shown, not minimized window, and
otherwise hides itself for real so that Windows activates what it would have activated without the picker.
Log line `stray` with `to: target` or `to: hide`. The one exception is the hand-off that waits for Alt's
release (section 13), when the panel keeps the focus on purpose.

### 5.6 The picker key again, and a held key

Pressing the picker key while the panel is open closes it. A key held down repeats, and a repeat must
not close what the first press opened: `Toggle()` returns at once while `keyHeld` is true; an accepted
press sets `keyHeld := true` and starts a 20 ms timer that clears it (and stops itself) once
`GetKeyState(key, "P")` is false. Section 11 check D covers what a synthetic test can and cannot show.

### 5.7 A snap key while the panel is open

With the panel open, the active window is the panel. A direct snap key (or any script calling
`SnapLeftHalf()`) must act on the target instead. One hook in the library does it, with no change to
`hotkeys.ahk`'s table and none to how the 28 keys are registered:

```ahk
static Resolve := ""        ; "" or a function (hwnd) => hwnd: the window to snap instead of the resolved one
```

In `Snap._Place`, right after the window is resolved: `if Snap.Resolve != "" && hwnd` then `hwnd :=
Snap.Resolve.Call(hwnd)`, `res.hwnd := hwnd`. `SnapPicker.Init()` sets it to a function that returns its
argument unless the argument is the open panel; then it does steps 1 to 3 of section 5.4 (reason
`redirect`), calls `Snap._MaskMenu()` once more now that the target is the foreground window, and
returns the target (0 if it is gone, which the library refuses as `no-window`).

So with the panel open, Ctrl+Win+Alt+Left puts the target on the left half and closes the panel.

### 5.8 Other cases

| Case | Behaviour |
| --- | --- |
| Target is maximized, minimized or snapped by Windows | the library's step 8 handles it; the click-to-place budget still applies |
| Target cannot take the cell (`size-limit`, `fixed-size`) | as with a hotkey: the library's anchoring and tooltip |
| Target belongs to an elevated program, script not elevated | the panel opens; the pick is `refused` / `access-denied` with the library's tooltip |
| Target stops answering | the pick is `refused` / `busy` after the library's 200 ms probe |
| Work area smaller than the panel | the panel's top-left corner goes to the work area's top-left |
| Theme or scale changed since the last opening | picked up at the next opening |
| Script exits | fonts, bitmap and DC are deleted in an `OnExit` function |
| High-contrast themes | not designed for; the fixed palette is used |

## 6. The hotkey

**Ctrl+Win+Alt+Space.** In `hotkeys.ahk`: `SnapPickerKey := "Space"`, bound with the same
`SnapModifier` as the snap keys, so moving the modifier moves the picker too.

- It sits with the others: the left hand already holds Ctrl, Win and Alt, which are the three keys
  directly left of the space bar; the thumb drops onto Space. No letter to remember.
- It clashes with none of the 28 snap keys (Space is unused in `SnapKeys`).
- Windows: Win+Space, Win+Ctrl+Space and Win+Shift+Space switch input languages, Alt+Space opens a
  window's system menu, Ctrl+Space toggles some IMEs, Win+Alt+Space is PowerToys' Command Palette. None
  of them is the three modifiers together, and no row adds Shift (Ctrl+Win+Alt+Shift is the Office
  key). **Not measured**; scenario P11 checks that nothing else reacts. PowerToys is not on the VM.
- Inside the panel, a plain Space activates the current item; that is a window message, not the hotkey.

## 7. Timing

| What | From | To | Limit | Target |
| --- | --- | --- | --- | --- |
| **Pick to window in place** (Dan's rule) | the button release or Enter reaching the panel | the target's frame on its final rectangle **and** the panel gone from the screen | **under 400 ms** | under 100 ms |
| Picker key to panel visible | the key reaching the script | the complete first screen on the screen | under 100 ms | under 50 ms |
| The same, inside the script (`open` log line) | entry of `Toggle()` | end of `Present()` | under 30 ms | under 15 ms |
| Grid tile to grid screen | the button release or Enter | the complete grid screen on the screen | under 100 ms | under 50 ms |
| One `Render()` + `Present()` | | | under 10 ms | under 5 ms |

The pick adds two calls (`SetForegroundWindow`, `ShowWindow`) in front of the library's snap, whose
worst measured time on the VM is 84 ms (`design.md` section 4). If one `Render()` takes 10 ms or more
on the VM, the builder keeps a second bitmap of the screen without any current item and redraws only the
tiles that changed.

## 8. Files and API

```
scripts/windows/snap-picker.ahk     new. #Include lib/snap.ahk; class SnapPicker; SnapPickerBind()
lib/snap.ahk            + GroupRows / Groups (section 3), + Resolve and its two lines in _Place (5.7)
hotkeys.ahk             + the picker section below
main.ahk                + #Include scripts\windows\snap-picker.ahk after lib\snap.ahk
test/picker-test.ahk    new. In-process harness: includes the library, drives the panel with real input
test/picker-keys.ahk    new. Separate process against a running main.ahk: the hotkey, clicks, outside timing
test/pickcheck.py       new. Host side: checks screenshots against this document's geometry and palette
test/vm.sh              `main` also sets SNAP_PICKER_LOG for the script it starts
test/run-all.sh         + the picker scenarios
README.md, test/README.md, docs/design.md section 13     the picker, its key, its tests
```

```ahk
; ---- layout picker ------------------------------------------------------------
SnapPicker.Theme := "auto"            ; "auto" follows Windows' app theme; "light" or "dark" forces one
SnapPickerKey := "Space"              ; with SnapModifier: Ctrl+Win+Alt+Space opens the picker
SnapPickerBind(SnapModifier, SnapPickerKey, SnapKeys)
```

`SnapPickerBind(modifier, key, keys := "")`: `Hotkey(modifier key, (*) => SnapPicker.Toggle())`, records
`key` for section 5.6, builds the key hints from `keys` (a row's action is a function named
`Snap<LayoutName>` or a layout name), calls `SnapPicker.Init()`.

| `SnapPicker` member | Meaning |
| --- | --- |
| `Theme` | `"auto"`, `"light"`, `"dark"` |
| `LogFile` | path of a JSON-lines log, `""` = none. When it is `""` at `Init()`, it takes the environment variable `SNAP_PICKER_LOG` (normally unset). That is how the tests log a real `main.ahk` without editing `hotkeys.ahk`: `test/vm.sh main` starts it with `SNAP_PICKER_LOG=C:\ahk-gordon\out\picker.jsonl` |
| `StayOpen` | test only: `true` ignores `away` (for screenshots) |
| `Init()`, `Open(win := "A")`, `Close(why := "esc")`, `Toggle()` | as described; `Open` returns true when the panel opened |
| `IsOpen`, `Hwnd`, `Target` | state |
| `Model()` | `{tiles: [layout...], grids: [{group, title, cols, rows, extras: [layout...]}]}` |
| `Geometry(dpi)` | panel size and every item of both kinds of screen with its rectangles, for a DPI, without showing anything |
| `Items`, `Screen`, `Cur`, `CurBy`, `Footer` | the items of the screen now showing (`id`, `kind`, `rect`, `thumb`, `fill`, numbers of the grid and cell), `"first"` or the grid's id, the current item's id or `""`, `"mouse"` or `"keys"`, the footer's left text |
| `Last` | the last pick (section 5.4) |

Item ids: `layout:LeftHalf`, `grid:Sixths` (`grid:Name:3x2` when a group has several grids), `cell:2,1`,
`back`.

Log lines (`ev`): `open` (`ms`, `activate`, `dpi`, `theme`, `panel`, `target`), `refuse` (`reason`), `screen` (`to`,
`by`, `ms`), `cur` (`id`, `by`), `pick` (`id`, `by`, `grid`, `ms`, `handMs`, `snap` = the library's
result JSON), `close` (`why`).

Builder's notes: AutoHotkey names are case-insensitive (`s` and `S`, `r` and `R` collide); a handler
registered with `OnMessage` sees every window of the script, so each starts by comparing `hwnd`; text
with characters outside ASCII is written with `Chr()`.

## 9. Test plan

Everything runs on the VM. The VM is shared: every batch that sends input, needs focus or takes
screenshots runs as one host command under `winvm lock`; before a screenshot is trusted, the visible
top-level windows are listed (`inventory.ahk windows`) and must be only the backdrop, the test windows,
the panel and the shell. Never `winvm down`. Leave 1280x800 at 100%, test windows closed, none of your
AutoHotkey processes running, the theme value as found.

### How things are measured

- **Expected geometry** is computed by the test from this document (section 2.3), not read from the
  picker: `picker-keys.ahk` and `pickcheck.py` each carry their own copy of the DIP table, `S()`, the
  tile order of section 2.1 and `EdgeAt`. `picker-test.ahk` additionally compares the picker's own
  `Geometry()` and `Items` with that.
- **Pixels**: PNG screenshots (`ScreenGrab` in the VM, or `winvm screenshot`), compared exactly with
  the palette of section 2.7. Fills are solid, so a fill is found as the bounding box of the pixels of
  its colour inside the thumbnail interior.
- **Frame**: `DwmGetWindowAttribute(hwnd, 9)` against the cell the harness computes with its own
  formula, as in `snap-test.ahk`.
- **Time, outside**: `picker-keys.ahk` is a separate process. It notes `QueryPerformanceCounter`, sends
  the click or key (`SendLevel 1` for keys), and polls the target's DWM frame.
- **Time, on screen**: one screen grab per sample (about 16 ms each), as `EdgesOnScreen` in
  `snap-test.ahk`: the time of the first sample from which the criterion holds and keeps holding.
- **Time, inside**: the `ms` of the `open`, `screen` and `pick` log lines.
- Test scripts are started **after** any scale change, so their own coordinates are physical pixels.

Displays D1 to D5 are those of `design.md` section 11. **D4-live**: `main.ahk` started at D1, then the
display switched to D4 without restarting it. Test target unless stated: `regedit` (fits every cell).

### Scenarios

| # | What | Display | Trigger | Pass criterion |
| --- | --- | --- | --- | --- |
| P1 | Model from the table, no window | any | `picker-test.ahk 1` | layout tiles are exactly the 13 names of section 2.1 in that order; grid tiles are Quarters 2x2, Sixths 3x2, Row thirds 1x3 in that order; Row thirds has extras `TopTwoThirds`, `BottomTwoThirds`; each of the 28 layout names is reachable exactly once |
| P2 | The table drives the picker: at run time add `["TestNinth", "Centre ninth", "Ninths", 3, 3, 2, 2, 1, 1]` and `["TestWide", "Top half, left three quarters", "Halves", 4, 2, 1, 1, 3, 1]`, rebuild | any | `picker-test.ahk 2` | a fourth grid tile `grid:Ninths` 3 x 3 with 9 cells, cell 2,2 labelled `Centre ninth`, the other eight `Column c, row r`; `TestWide` is the fifth layout tile and every later tile moved one place; the panel height equals the section 2.3 sum for 14 and 4 tiles; clicking cell 3,3 snaps to `SnapToCell(3, 3, 3, 3)` exactly |
| P3 | Geometry arithmetic at 96, 120, 144, 168 and 192 DPI, no window | any | `picker-test.ahk 3` | panel size and every rectangle of the table in section 2.3 for 96, 120, 144; at every DPI all tiles have the same size and all gaps the same size; no two item rectangles overlap; every item lies inside the panel; every thumbnail cell equals `Snap.CellRect` of its interior |
| P4 | First screen, pixel check from a screenshot, light and dark | D1, D3, D4 | `picker-test.ahk 4`, then `pickcheck.py first` on the PNGs | panel at the position of section 2.3; for each of the 13 layout tiles the bounding box of `zone` pixels in its interior equals the expected cell rectangle exactly; for each grid tile the `zoneSoft` blocks equal the expected cells minus the grid lines; outline, lines, dividers at their expected pixels; every pixel of the panel is a palette colour (no blended pixel), except inside the text rectangles, the outermost `S(LINE)` ring and, in the Round variant, the `S(8)` x `S(8)` box in each corner |
| P5 | Grid screens, pixel check, light and dark | D1, D3, D4 | `picker-test.ahk 5`, `pickcheck.py grid` | the same for the three grid screens: large grid at its rectangle, every cell's `zoneSoft` box equals its cell minus separators, extra tiles as in P4, palette-only outside text |
| P6 | **A thumbnail depicts where the window lands**: for each of the 28 layouts, make its item current with the mouse (open its grid first where needed), grab the panel, click, read the target's frame | D1, D3, D4, D5 | `picker-test.ahk 6` | the item's `accent` bounding box, as fractions of the interior (left, top, right, bottom), differs from the frame as fractions of the work area by at most 1.5 interior pixels on every side (large cells: 1.5 + `S(LINE)`); the snap is `exact` with error `0/0/0/0`; the footer text at grab time is that layout's `label`; 28 of 28. Saves `<display>-p6-<name>-pick.png` and `-snap.png` (window over the magenta backdrop) and one JSON line per layout; `pickcheck.py sheet` builds a contact sheet of the 28 pairs |
| P7 | Mouse, one click: each of the 13 layout tiles, clicked at its centre through a running `main.ahk` opened with the hotkey | D1, D4 | `vm.sh main`, `picker-keys.ahk 7 regedit explorer notepad` | frame on the cell with error `0/0/0/0`; panel hidden; the target is the foreground window; frame on cell under 400 ms after the click was sent; 13 of 13 per kind |
| P8 | Mouse, two clicks: each grid tile, then each of its cells and extra tiles (15 picks); Back by button and by Backspace; a double-click on each grid tile | D1, D4 | `picker-keys.ahk 8 regedit` | after the first click the grid screen is complete on screen in under 100 ms and no window moved; each pick as P7; Back returns to the first screen with the target unmoved; after a double-click the grid screen is open and the target's frame is unchanged 500 ms later |
| P9 | Keyboard: (a) Right: current is `LeftHalf`; (b) Right x4: `Full`; Right again: still `Full`; (c) Down: `RightTwoThirds`; Down: `RightFourth` (row 3 is shorter); Down: Row thirds; (d) Home, Down x3, Enter: Quarters grid open, current `cell:1,1`; Right, Down, Enter: snapped to the bottom-right quarter; (e) grid Row thirds: Down x3: extra tile 1; Right: extra 2; Enter: bottom two-thirds; (f) Backspace from a grid: first screen, current is that grid tile; (g) Tab from the last item wraps to the first; (h) Space activates like Enter; (i) Esc | D1 | `picker-test.ahk 9` | current item and `CurBy = "keys"` as stated after every key; a focus ring of `S(RING)` in `focus` is on that item in the grab; (d), (e), (h) snap `exact`; (i) closes, the target is the foreground window and its frame is unchanged |
| P10 | Closing: the hotkey twice; a click on another window; Esc; Alt+F4; a click on empty panel area; a right-click on a tile | D1 | `picker-keys.ahk 10` | hotkey twice: closed, target foreground, frame unchanged; click-away: panel hidden within 100 ms, the clicked window is foreground, no frame changed; Esc and Alt+F4 as the hotkey; empty click and right-click: still open, nothing moved |
| P11 | Modifiers: open with separate key events (as `keytip.ahk`), release Ctrl, Win, Alt in all 6 orders; then Right; then Esc. Then, panel open, Ctrl+Win+Alt+Left with the 6 release orders. Target: Windows 11 Notepad | D1, D4 | `picker-keys.ahk 11` | after each release order the panel is still open, the Start menu is not, no other window appeared; Right makes `LeftHalf` current; after Esc and after the redirected snap, 0 changed pixels in Notepad's toolbar band 600 ms later (method of scenario 34); the redirected snap is `exact` on the left half, panel closed, Notepad foreground |
| P12 | No eligible window: desktop active, taskbar active, Start open, `gui-borderless` active | D1 | `picker-keys.ahk 12` | 300 ms after the key the panel is not visible; a tooltip with the text of section 5.1 is; no top-level frame changed; log has `refuse` with reasons `shell`, `shell`, `no-frame`, `no-frame` |
| P13 | The target is the window you were in: A (notepad) active with B (explorer) and C (regedit) open; open, click `RightHalf`. Then target maximized; then target arranged by Win+Left | D1, D4 | `picker-keys.ahk 13` | only A's frame changed, to the right half, `exact`; B, C and the panel's own rectangle (while open) unchanged; from maximized and arranged: `exact`, `IsZoomed` 0, `IsWindowArranged` 0, under 400 ms |
| P14 | Panel position | D1, D3, D4, D5 | `picker-test.ahk 14` | panel rectangle equals section 2.3 (D5: centred on the shifted work area `61,41 1219x711`); also with the target maximized and with the target half off the left screen edge |
| P15 | Crisp after a live scale change | D4-live; and started at D4, switched to D1 | `picker-keys.ahk 15`, `pickcheck.py first` | panel 744 x 601 (496 x 400) at its expected position; `GetDpiForWindow(panel)` 144 (96); P4's pixel check passes; a click at the centre of tile `CenterThird` snaps to the centre third |
| P16 | Theme: `Theme := "dark"`, `"light"`; then `"auto"` with `AppsUseLightTheme` set to 0 and back | D1 | `picker-test.ahk 16` | P4 passes with the dark and the light palette; `"auto"` follows the registry value at the next opening; the value is restored to what it was (record it in `vm-setup.md` if a run is interrupted) |
| P17 | Time, picker key to panel: 30 openings | D1, D4 | `picker-keys.ahk 17` | on screen (probe pixels: `panelBg` near the four inner corners, the `zone` of tile 1, a `zoneSoft` cell of the last grid tile) under 100 ms after the key was sent, every time; `open` log `ms` under 30 every time; prints median and worst |
| P18 | Time, pick to window in place: every kind of `apps.ahk open all`, 5 picks each cycling through layout tiles and cells; start states floating, maximized, arranged | D1, D4 | `picker-keys.ahk 18` | frame on the cell (or the expected `size-limit` / `fixed-size` frame) under 400 ms after the click was sent; on screen: edges on the cell and no panel pixel left, under 400 ms; `pick` log `ms` under 400; prints median and worst per kind |
| P19 | Windows that cannot take the cell or refuse: `calc` to a sixth; `charmap` to the right half; `stall.ahk` 2 s into its stall | D1 | `picker-test.ahk 19` | `size-limit`, `fixed-size`, `refused` / `busy` exactly as scenarios 15, 17 and 19 of `design.md`; panel closed each time; `busy` returns in under 300 ms |
| P20 | Target closed while the panel is open, then a click on a tile | D1 | `picker-test.ahk 20` | no window moved; panel closed; tooltip `Snap picker: that window has closed`; log `close` / `gone` |
| P21 | Display change while open (D1 to D2) | D1 | `picker-keys.ahk 21` | panel closed, log `close` / `display`; the next opening is centred on the new work area |
| P22 | Hover and press: move over tile 7, press without releasing, move off, release; move over tile 7 again | D1 | `picker-test.ahk 22` | grabs show `tileHover` then `tilePressed` behind tile 7 and `accent` in its thumbnail; release off the tile snaps nothing and the panel stays open; a panel opened with the cursor resting where tile 7 appears shows no hover until the cursor moves |
| P23 | Regression of the direct keys with the picker included: scenarios 2, 3, 26 and 34 of `design.md` | D1, D4 | as there | unchanged criteria; `Snap.Resolve` is set and returns its argument |
| P24 | Manual, real keyboard (Dan's PC): hold Ctrl+Win+Alt+Space for two seconds | Dan's PC | by hand | the panel opens once and stays open |
| P25 | Manual, two monitors at different scales (Dan's PC): open on a window of each monitor; pick | Dan's PC | by hand | the panel is on the target's monitor, sharp on both; the window snaps on its own monitor; `Snap.Last.err` `0/0/0/0` |
| P26 | Header baseline (picker fix round 1): the first screen and the Sixths screen, light and dark | D1, D3, D4 | `picker-test.ahk pixels` | the header's ink split into pieces (runs of inked columns more than `S(8)` apart); for each piece the most common bottom row of its strongly inked columns; all pieces (title, target title, Back) on the same row |
| P27 | The closed panel never keeps the focus (picker fix round 1). Control: Win then Esc without the panel. Panel open, Right, Win (Start opens, the panel closes `away`), Esc. Panel closed by Esc, then every test window minimized; the same after an `away` close | D1, D4 | `picker-keys.ahk focus` | after Start closes the target is the foreground window (as in the control), the panel is not, nothing moved; with every test window minimized the foreground window is not the panel, and the picker key then opens nothing (refused) |
| P28 | No GDI object leak (picker fix round 1): 40 DPI changes in the script (`_Prepare` at 120, 144, 168, 96, ten times, each rendered) | any | `picker-test.ahk gdi` | `GetGuiResources(GR_GDIOBJECTS)` not higher after than before; control: five fonts made and not deleted raise it by exactly 5 |

Controls, so that the checks themselves are known to work: `pickcheck.py first` must fail on a
screenshot of the panel taken with `Theme` forced to the other palette, and P6 must fail when the
harness clicks tile `k` but compares with layout `k + 1`.

### What the independent verifier looks at

Show mode: `test/vm.sh bg picker-test.ahk show=<what> [theme=dark] [backdrop]` opens the panel on a
`regedit` target with `StayOpen`, puts it in the named state and keeps it until
`test/vm.sh run picker-test.ahk stop`. `<what>`: `first`, `hover:<LayoutName>`, `keys:<LayoutName>`,
`grid:<Group>`, `grid:<Group>:c,r` (that cell current), `gridkeys:<Group>:c,r`.

1. First screen, light and dark, at D1, D3 and D4, zoomed: every edge one clean pixel step, text sharp,
   equal gaps, nothing clipped at the panel edge, the order of section 2.1.
2. Hover, pressed and keyboard-focus states, one tile and one large cell each, light and dark.
3. The three grid screens, light and dark, at D1 and D4.
4. The contact sheet of P6 for D1 and D4: 28 pairs, thumbnail beside result; each window is where its
   thumbnail's solid block is, and the result screenshots show no gap (the two-backdrop method of
   `test/README.md` applies to any pair the verifier doubts).
5. The panel over a real desktop with real apps behind it (not the backdrop), light and dark: it reads
   as one tool, the target's title in the header is the window that was active.
6. D4-live: no blur anywhere (compare a 400% crop with the D4 crop).

### Not covered

More than one monitor and mixed DPI (P25, manual); a real keyboard and key repeat (P24, manual);
elevated targets under a non-elevated script (UAC is off on the VM); high-contrast themes; Windows 10;
scales above 150% beyond the arithmetic of P3; PowerToys or other tools that may own a key with Space.

## 10. Not in this version

Dragging across cells of the large grid to snap to a span; thumbnails in the monitor's own aspect ratio
(they are 16:10 on every monitor); the Windows accent colour; remembering the last pick; keeping the
panel open for a second window; number keys for cells; a tray icon or menu entry; snapping to another
monitor from the picker.

## 11. Four things only a measurement can settle

The builder runs each check once on the VM, follows the rule, and writes the result under this heading.

| | Question | Check | Rule |
| --- | --- | --- | --- |
| A | Does Windows round a caption-less popup and draw its edge when asked? (`vm-probe.md`: such windows are never rounded by default; asking with attribute 33 = 2 was not measured.) | Panel over the magenta backdrop at D1 with attributes 33 = 2 and 34 = `panelBorder`, ring not drawn. Read the pixel at the panel's top-left corner and the pixel in the middle of its top edge | corner pixel is backdrop **and** the edge pixel is `panelBorder`: ship **Round**. Anything else: ship **Square** |
| B | Are the mouse coordinates in `lParam` physical client pixels when the script was started at another scale? | D4-live: click at the centre of tile `RightTwoThirds` (P15 does this for `CenterThird`) | the right tile is hit: keep `lParam`. Otherwise every mouse handler takes `GetCursorPos` + `ScreenToClient` inside the physical context instead |
| C | Does `SetForegroundWindow` alone activate the panel from the hotkey? | P17: count the openings that needed the `WinActivate` fallback (log it) | none: remove nothing, the fallback stays as a guard. Any `nofocus` close: a defect, report it |
| D | Does the held-key guard see a synthetic hold? | `{Space down}` sent 20 times at 30 ms under held modifiers, then `{Space up}` | report how many `open` and `close` lines the log shows. No pass or fail: AutoHotkey's physical key state may ignore sent keys, which is why P24 is manual |

## 12. Choices that are Dan's taste

Each has a default built in; none blocks the build.

1. The key: **Ctrl+Win+Alt+Space**. (One line in `hotkeys.ahk`.)
2. The panel **closes after one snap**.
3. **Quarters take two clicks** (a 2 x 2 grid tile), like sixths. Putting the four quarters on the first
   screen is one word in `GroupRows`, and adds a fourth row of tiles.
4. A **fixed grey and blue palette** that follows Windows' light or dark setting, not the Windows accent
   colour.
5. **No label under each thumbnail**; the name and the direct hotkey of the item under the pointer are
   in the footer.

## 13. What the build measured and changed

Built 2026-11-12 on the test VM (Windows 11 25H2, AutoHotkey v2.0.30, software-rendered DWM). All of this
is in `scripts/windows/snap-picker.ahk`; the evidence is `test/run-all.sh`'s `<display>-picker.jsonl` and the screenshots
next to it.

**The four checks of section 11.**

| | Measured | Followed rule |
| --- | --- | --- |
| A | Panel over the magenta backdrop at D1 with attributes 33 = 2 and 34 = `panelBorder`: corner pixel `F600F6` (backdrop), middle of the top edge `BDBDBD` (`panelBorder`), the pixel below it `F3F3F3`. Windows also gives the panel its shadow. | **Round** ships (`SnapPicker.Edge := "round"`; `"square"` is still there). The pixel checks skip the outermost `S(LINE)` ring and the `S(8)` corner boxes, as section 9 says. |
| B | D4-live (`main.ahk` started at 1280x800 100%, display switched to 1920x1080 150% under it, `run-all.sh` step `D4-picker-live`): the panel came up at 744 x 601, `GetDpiForWindow` 144, every compared pixel as designed (0 of 378,740 wrong), and all 13 tile clicks hit their tile and snapped exactly. | `lParam` is kept. |
| C | `SetForegroundWindow` alone activated the panel in every opening of the final runs (`activate: direct`, 30 of 30 in each P17 run). | The `WinActivate` fallback stays as a guard. See "Focus" below for a variant that made it fail. |
| D | `picker-keys.ahk held` at D1: 20 `{Space down}` 30 ms apart under held Ctrl+Win+Alt, one `{Space up}`: 10 `open` and 10 `close` lines, panel closed at the end. The guard does not see a synthetic hold (AutoHotkey's physical state ignores sent keys, as expected), so the panel toggles on every second repeat. | Reported only; P24 (real keyboard) is still the test that counts. |

**Where the build departs from the text above, and why.**

- **Closed = parked, not hidden.** The panel is shown once at start and, while closed, sits at -32000,-32000,
  still shown. Opening is one `SetWindowPos` onto the screen (with `SWP_SHOWWINDOW` in case it was hidden).
  Measured with `test/showprobe.ahk` (a bare pre-drawn popup, 25 tries each): show to first seen on the
  screen median 50 ms after `ShowWindow`, 33 ms after a move from off the screen. Through the real hotkey this
  took the picker key to complete panel on screen from median 66 / worst 130 ms (hidden) to median 35 / worst
  52 to 81 ms (parked). When the panel still has the keyboard focus and nothing to hand it to (target gone,
  display change, focus refused), it is hidden for real (`ShowWindow 0`) so Windows activates another
  window; after `WM_DISPLAYCHANGE` / `WM_DPICHANGED` it is hidden too, so that Windows cannot bring a parked
  window back onto a new screen layout. Consequence: a list of visible top-level windows includes `Snap
  picker` at -32000,-32000 while it is closed, and Windows can hand that window the focus; section 5.5's
  "never keeps the focus" rule (fix round 1, below) takes it straight back.
- **The picture is copied before the panel takes the focus** (`Present` between the move and
  `SetForegroundWindow`, and once more after it): `SetForegroundWindow` waits for the target's thread to
  deactivate (3 to 36 ms measured), and the panel's pixels should not wait for that.
- **Alt and the focus hand-back.** Closing with the picker key, Esc, Alt+F4, a pick or a snap key while the
  panel is open gives the focus back to the target only once Alt is up; until then the panel keeps it, parked
  off the screen (`_HandOff`, at most 3 s). Measured before: a Ctrl+Win+Alt+Left with the panel open made
  Notepad show its access-key badges in all 6 release orders (4,070 changed pixels in its toolbar band),
  because the Alt release reached Notepad after it got the focus back. With the hand-off: 0 in all orders.
  A snap key pressed again during the wait still goes to the target (`Snap.Resolve` maps the parked panel to
  it). The `Snap._MaskMenu()` call that section 5.7 puts in `Resolve` is gone: the target never sees Alt.
- **Focus (tried and dropped).** Sending the library's Ctrl key event pair from the picker key, while the
  target still had the focus, also stopped the badges, but that injected input made Windows refuse
  `SetForegroundWindow` to the script (29 of 30 openings fell back to `WinActivate`, 45 ms inside the script,
  and twice the keys then did not reach the panel). Not shipped. What remains: a program that sends
  Ctrl+Win+Alt+Space in one burst releases Alt into the target before the panel has the focus, and Notepad
  shows its badges; the race of `design.md` section 9. The tests therefore send the picker key as a keyboard
  does (modifiers down one by one, released 90 ms after Space).
- **Every input handler starts with `Critical(1000)`.** With `Critical("On")` AutoHotkey checks the message
  queue every 16 ms even in a critical thread, and a key arriving while the previous key's handler was still
  running was handled as unmonitored and lost (seen: `Enter` into a grid then `Tab` 6 ms later; the Tab
  vanished). With a 1000 ms check interval the keys queue up and are handled in order.
- **"away" is also seen through `EVENT_SYSTEM_FOREGROUND`** (a `SetWinEventHook` installed at `Init`), in
  addition to `WM_ACTIVATE`: with the `WinActivate` fallback the panel did not get a `WA_INACTIVE` when
  another window was clicked. The hook re-checks the foreground window before closing.
- **No input method on the panel** (`ImmAssociateContextEx(panel, 0, 0)`): there is nothing to type into,
  and the first opening after start took the focus in 27 ms without it against 36 ms with it (one sample
  each, not a real measurement; the first opening is still the slowest).
- **The geometry is cached** per DPI and table signature (the table is still re-read at every opening, so a
  row added at run time appears at the next one). `Render` takes 1.2 to 3.3 ms, `open` 7 to 22 ms in the
  script.
- **Log.** `open` also has `qpcIn` / `qpcOut` (QueryPerformanceCounter ms, comparable with the test
  process's clock) and `steps` (prepare, render, place, show, foreground, present); a `handoff` line says
  how long the focus waited for Alt.

**Tests that differ from section 9.** The pixel checks are in AutoHotkey (`test/lib/pickgeo.ahk` paints the
expected panel from this document; `PG_Compare` compares every pixel outside the text bands) instead of a
`pickcheck.py`. P6 is folded into P7 and P8: for each of the 28 layouts the item is hovered with the real
mouse, the thumbnail's (or large cell's) `accent` block is read off the screen and must equal the expected
rectangle and depict the cell within 1.5 interior pixels (+ `S(LINE)` for a large cell), then the click, and
the target's frame must be exactly on the cell. Not built: P18 (every app kind, start states for each), P19
(calc / charmap / stall through the picker; Notepad's 322 px minimum width is met at the 25% tiles and is
accepted as `size-limit` when the anchor rule holds), P21 (display change while open), the D5 position of
P14, the contact sheet. P24 and P25 are manual.

**Final numbers** (`test/run-all.sh`, run `test/artifacts/run-20261112-070839`, all displays; D4's picker-keys
step re-run in `test/artifacts/d4-rerun` after the test fix below):

| | D1 1280x800 100% | D4 1920x1080 150% |
| --- | --- | --- |
| Click or Enter to the target's frame on its cell (58 picks by mouse, 31 by keyboard) | median 38 ms, worst 78 (mouse), 102 (keyboard) | median 40 ms, worst 95 (mouse), 83 (keyboard) |
| Picker key (Space press) to the complete first screen on the screen, 106 openings | median 35 ms, worst 81 | median 38 ms, worst 65 |
| The same inside the script (`open` log, 30 openings) | median 12 ms, worst 18 | median 14 ms, worst 19 |
| Grid tile click to the complete grid screen on the screen, 15 | median 50 ms, worst 66 | median 53 ms, worst 82 |

Every pick ended exactly on its cell (`err` 0/0/0/0), except Notepad at the 25% tiles: its minimum width is
322 px against a 320 px cell, `size-limit`, anchored as `design.md` section 5 says. In the first full run
the D4 picker step failed twice: one grid screen reached the screen 100.9 ms after the click (limit 100), and
the test read a hovered large cell's block 120 ms after moving the mouse, before it was on the screen (the
hover was logged 420 ms after the move, under load). The test now polls for the hovered block (up to
800 ms); the re-run passed 208 of 208, grid screen worst 82 ms. The 100.9 ms is a real sample over the
target and is not explained beyond this VM's compositor (a repaint of the same size measured 50 to 82 ms
elsewhere in the run).

**Picker fix round 1** (after the first independent verification, `test/artifacts/picker-round-1`).

- **The closed panel took the keyboard focus** (verifier: Win with the panel open, then Esc to close Start,
  left the parked panel active and typing went nowhere; also with every window minimized). Cause: parked, the
  panel is a shown window; Start gives the focus back to the window that was active when it opened (the
  panel), and minimizing the last window activates the next shown one. Fix: the rule at the end of section 5.5
  (`_StrayTick`). Reproduced first with the new `picker-keys.ahk focus` (P27): 3 of its checks failed on the
  old code (foreground `Snap picker` after Start, and after minimizing everything); all pass after the fix at
  D1 and D4, and the foreground after Start is the target, as in the control run. With every test window
  minimized Windows activates the taskbar (`Shell_TrayWnd`).
- **Header baseline** (verifier: the target's title sat 2 px higher than the title at 100%, about 3 px at
  150%). Cause: each text was centred on its own. Fix: section 2.6, one baseline. P26 measures it from the
  screen: old code rows 17 / 15 (100%), new code the same row for every piece at D1, D3 and D4, light and dark.
- **Fonts deleted while selected** (code review, low). `_Prepare` deleted the old fonts while `_Text` had left
  one selected into the memory DC. It now selects the DC's original font (`_fontOld`) back first, and
  `_OnExit` does the same. Measured on this Windows 11 (P28): `DeleteObject` on a selected font returns 1 and
  the font is freed when the DC lets go of it (count 20, 20, then 19), so 40 DPI changes did not raise the GDI
  object count with the old code either (18 before and after; the control of five undeleted fonts raised it by
  5). The change follows the documented rule ("do not delete an object while it is selected") and costs nothing.
- Full `test/run-all.sh` after the fixes (`test/artifacts/run-20261112-092852`): every picker step passed
  except one D4 P26 check, a test fault (Back's arrow, 10 empty columns from "Back" at 150%, was taken for a
  piece of its own; the gap threshold is now `S(8)`; rerun passed at D1, D3, D4), and D1 snap scenario 20
  hit a sharing violation reading the test's window registry (`windows.tsv`) and passed on rerun. Picks: click
  or key to frame on the cell, median 38.5 / worst 86.8 ms (D1) and 46.5 / 80.4 ms (D4); picker key to the
  complete first screen on the screen, median 36.4 / worst 67.9 ms (D1) and 39.2 / 129.7 ms (D4; P17's own 30
  openings worst 70.1 ms; the script's `open` worst 26.6 ms).
- One more harness fix from the reruns: `picker-test.ahk pixels` run straight after a resolution change found
  117 wrong pixels at the screen centre, the mouse pointer (this VM draws it into the screen image, and a
  resolution change puts it at the centre, on the panel). The test now parks the pointer in the work area's
  top-right corner first; rerun at D1: 0 wrong pixels.
