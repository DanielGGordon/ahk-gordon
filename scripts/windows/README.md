# Window shortcuts

[← All shortcuts](../../README.md)

[Layout picker](#layout-picker) · [Snap one window](#snap-one-window) · [Arrange several windows](#arrange-several-windows) · [Save and restore](arrangements.md)

## Layout picker

**Ctrl+Win+Alt+Space** opens a small panel in the middle of the screen the active window is on. It shows
every layout as a miniature screen with the target area filled in; click one and the window you were in
snaps there, exactly as its hotkey would, and the panel closes.

![Layout picker with the left two-thirds selected](../../docs/screenshots/picker-1-layouts.png)

*Choose a tile to move the active window. The footer shows the matching shortcut.*

![Dark layout picker showing the six-cell grid](../../docs/screenshots/picker-2-sixths.png)

*Choose Sixths, then select a cell. Press Backspace to return to the first screen.*

- **First screen.** The common layouts first, one row per family: the four halves and the whole work area;
  the three column thirds and the two two-thirds; 25% | 50% | 25%. Below the line, "More grids": quarters
  (2 x 2), sixths (3 x 2) and row thirds (1 x 3).
- **Two clicks for the grids.** Click a grid tile and the panel shows that grid large, every cell labelled;
  click a cell. Row thirds also offers its top and bottom two-thirds as tiles under the grid. **Back** (or
  Backspace) returns to the first screen.
- **The footer** names the layout under the pointer and its hotkey (`Left two-thirds   Ctrl+Win+Alt+E`),
  so the picker teaches the keys it stands in for.
- **Keyboard.** Arrow keys move through the tiles (the focus ring shows where you are), Tab and Shift+Tab
  go through them in reading order, Home and End jump to the first and last, Enter or Space picks,
  Backspace goes back from a grid, Esc closes. A snap hotkey pressed while the panel is open
  (Ctrl+Win+Alt+Left, ...) snaps the window you were in, not the panel, and closes it.
- **Closing without a snap:** Esc, the picker key again, Alt+F4, or a click anywhere outside the panel.
  The window you were in keeps its place and gets the focus back. Pressing Win with the panel open closes
  it too; when you close Start again, the window you were in has the focus, as it would without the picker.
- The panel follows Windows' light or dark app theme (`SnapPicker.Theme := "light"` or `"dark"` in
  `hotkeys.ahk` forces one); it is drawn for the scale of its screen, so it is sharp at any DPI. The key is
  the line `SnapPickerKey := "Space"`, under the same `SnapModifier` as the snap keys.
- Nothing to pick (the desktop, the taskbar, Start, a window without a frame was active): the panel does
  not open; a tooltip says why.
- Released Alt: the panel keeps the keyboard until Alt is up, so pressing the picker key again or a snap key
  while it is open never hands a lone Alt release to your window (no key tips, no menu bar). The [Alt key timing](#snap-one-window)
  also affects the picker. A program that sends Ctrl+Win+Alt+Space in one burst
  releases Alt into your window before the panel can take the keyboard, and Notepad then shows its badges.

On the test VM the panel is on the screen 35 ms after the key at 100% and 38 ms at 150% (medians of 106
openings; worst 81 and 65 ms), and a click puts the window on its cell in 38 / 40 ms (medians; worst
78 / 95 ms; by keyboard worst 102 ms). Details: [picker-design.md](../../docs/picker-design.md) section 13.

## Snap one window

All with **Ctrl+Win+Alt** held. Where the key sits on the keyboard is where the window goes.

| Key | Snaps the active window to | Function |
| --- | --- | --- |
| Left / Right | left / right half | `SnapLeftHalf`, `SnapRightHalf` |
| Up / Down | top / bottom half | `SnapTopHalf`, `SnapBottomHalf` |
| U / I / J / K | top-left / top-right / bottom-left / bottom-right quarter | `SnapTopLeftQuarter`, `SnapTopRightQuarter`, `SnapBottomLeftQuarter`, `SnapBottomRightQuarter` |
| D / F / G | left / centre / right third (columns) | `SnapLeftThird`, `SnapCenterThird`, `SnapRightThird` |
| E / T | left / right two-thirds | `SnapLeftTwoThirds`, `SnapRightTwoThirds` |
| C / V / B | left fourth (25%) / centre half (50%) / right fourth (25%) | `SnapLeftFourth`, `SnapCenterHalf`, `SnapRightFourth` |
| Y / H / N | top / middle / bottom third (rows) | `SnapTopThird`, `SnapMiddleThird`, `SnapBottomThird` |
| O / L | top / bottom two-thirds (rows) | `SnapTopTwoThirds`, `SnapBottomTwoThirds` |
| 7 / 8 / 9 | top-left / top-centre / top-right sixth (3 x 2 grid) | `SnapTopLeftSixth`, `SnapTopCenterSixth`, `SnapTopRightSixth` |
| M / , / . | bottom-left / bottom-centre / bottom-right sixth | `SnapBottomLeftSixth`, `SnapBottomCenterSixth`, `SnapBottomRightSixth` |
| Enter | the whole work area (not maximized) | `SnapFull` |

Windows already owns Win+Arrow, Win+Shift+Arrow, Win+Ctrl+Arrow and Win+Alt+Arrow, and editors use
Ctrl+Alt+Arrow, hence Ctrl+Win+Alt. Shift is never added: Ctrl+Win+Alt+Shift is the Office key.

Releasing Alt does not show Windows 11 Notepad's access-key badges: while Alt is still held, each snap
sends one Ctrl key event pair (a held Ctrl goes up and down again and stays held), so the app does not
take the release for a lone Alt tap (`Snap.MaskAlt := false` turns it off; details in design section 9).
One case it cannot cover: the hotkey runs on the script's thread 0.2 to 3.3 ms after the key arrives, so a
program that sends the whole Ctrl+Win+Alt+key chord in one burst (a macro tool, another script's
`Send "^#!{Left}"`) can release Alt before that pair goes out; then Notepad shows its badges (press Esc).
On the test VM that happened on 3 of 60 first presses after a restart, and on every press when the snap
was held back 20 ms. Keys pressed by hand are released tens of milliseconds apart, but no real keyboard
was tested.

## Arrange several windows

The keys above move **one** window, the active one. A **layout** moves **several**: one key takes the
windows you used last and fills the whole screen with them, one window per place, every one placed as
exactly as a single snap.

All with **Ctrl+Win+Alt** held. The digit is the number of windows (5 is the one with the 50% in the middle).

| Key | Layout | Windows | Where the most recent window goes | Function |
| --- | --- | --- | --- | --- |
| 1 | top half, bottom half | 2 | top | `SnapSplitTopBottom` |
| 2 | left half, right half | 2 | left | `SnapSplitLeftRight` |
| 3 | three equal columns | 3 | left column | `SnapSplitThreeColumns` |
| 4 | four-way, 2 x 2 | 4 | top left | `SnapSplitFourWay` |
| 5 | 25% \| 50% \| 25% columns | 3 | the 50% in the middle | `SnapSplitWideCenter` |
| 6 | six-way, 3 x 2 | 6 | top left | `SnapSplitSixWay` |

- **Which windows.** The active window, then the window you were in before it, and so on, as many as
  the layout has places: the windows Alt+Tab would show (no tool windows, dialogs, the desktop, the taskbar
  or the picker panel), minimized and hung windows skipped. Always-on-top windows count by when you used
  them too. Windows on any monitor count, and all of them move to the monitor the active window is on
  (`SnapSplit.AnyMonitor := false` takes only windows already there).
- A window that cannot be moved (it stopped responding, or it belongs to a program running as
  administrator while this script does not) is passed over, and the next window takes its place.
  A window that was only not responding is taken again as soon as it answers.
- **Where they go.** The most recent window gets the first place: the middle for 25% | 50% | 25%,
  otherwise the top left, and the others follow left to right, then top to bottom (for 25 | 50 | 25: middle,
  left, right).
- **Press the same key again** and every window moves on by one place (the last one to the first place),
  so a second press is how you get a different window into the middle. That works while the same windows
  are still the most recent ones and still where the last press put them; otherwise the key starts over.
  Holding the key down does it once, not once per key repeat.
- The window you were in keeps the keyboard focus. The windows of the layout come to the front, the one
  you were in on top; always-on-top windows stay on top (also an always-on-top palette that belongs to one
  of the windows). A maximized window is restored into its place.
- **Fewer windows than places:** the first places are filled and the rest stay empty. **No window at all**
  (everything minimized): nothing moves and a tooltip says so.
- A window that cannot be as small as its place (Edge is at least 502 px wide, so it overlaps its
  neighbour in a 25% column at 1280 x 800) behaves as in single snapping: it keeps its own minimum size
  and stays inside the screen.
- "The window you were in before" is read from the stacking order of the windows (clicking a window puts
  it on top). So a window that came to the front without you clicking it (an app that pops a window up
  behind your back, a window another program raised) counts as more recent than the one you used before.
  Always-on-top windows are always at the front, so for them the script remembers when you activated
  them; one you last used before the script started counts as the oldest.

On the test VM (no graphics card, so slower than a normal PC) a layout of ordinary windows takes about 13
to 50 ms from the key press to the last window in its place (the slowest single press measured: 113 ms).
The slowest case is six maximized windows of big apps: typically 75 ms at 1280 x 800 and 95 ms at
1920 x 1080 150%, at worst 207 ms in 110 presses at three display settings, when Windows Terminal, which cannot be as narrow as its
place, first lands half off the screen and is pulled back once it has laid itself out. The windows are
moved all at once, not one after the other. Details and every number: [design.md](../../docs/design.md) section 19,
*Measured*.

[Save an arrangement](arrangements.md) · [Use the snapping library](../../lib/README.md)
