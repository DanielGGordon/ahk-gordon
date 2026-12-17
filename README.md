<img src="assets/icon.svg" width="64" height="64" alt="">

# ahk-gordon

Dan's AutoHotkey v2 scripts. Stock AutoHotkey v2.0 or later, no other dependencies.

The first feature is **pixel-perfect window snapping**: halves, thirds (columns and rows, and
two-thirds), quarters, a 3 x 2 grid of sixths, a 25% | 50% | 25% column layout, and one general
"grid cell" function underneath them all. On top of it, **layouts** fill the whole screen with your last
few windows at once (Ctrl+Win+Alt+1 to 6), and **saved arrangements** put every window back where it
was (Ctrl+Win+Alt+F5 saves, F1 restores; three slots). Windows that share an edge meet with no gap and no overlap
between what you actually see of them, and outer windows sit flush against the edges of the screen's
work area (the screen minus the taskbar). Every snap finishes in well under 400 ms.

## Run it

1. Install [AutoHotkey v2](https://www.autohotkey.com/) (v2.0 or later; tested with v2.0.30).
2. Double-click `main.ahk` (or put a shortcut to it in `shell:startup`).
3. Press **Ctrl+Win+Alt** plus a key from the table below. The active window snaps.

`main.ahk` is the entry script; every key and setting lives in `hotkeys.ahk`. To move all snap keys to
another modifier, change the one line `SnapModifier := "^#!"`, or press **Ctrl+Win+Alt+S**: the shortcut
editor changes any key for you and restarts the script (see below). A second set of keys, the chords a
QMK keyboard sends for the same snaps (Ctrl+Shift+Alt+F13 and the like), lives in `keyboard-keys.ahk`
(see *Keyboard keys* below). Small scripts of their own ("pause Chrome", "type today's date") live in
`scripts\` with their keys in `script-keys.ahk`, and **Ctrl+Shift+F24** brings this folder up to GitHub's
`main` and restarts (see *Scripts and the Update key* below).

## Clipboard history

Copy some text or a screenshot, copy something else, then press **Win+V** in the app where you
want to paste. This opens AutoHotkey's own history. Windows clipboard history can stay off.

- **With the rest of the shortcuts**, run `main.ahk`. Change Win+V in the shortcut editor or edit
  `ClipboardHistoryKey` in `hotkeys.ahk`. Ctrl+Win+Alt+V still snaps a window.
- **For clipboard history alone**, copy [`lib/clipboard-history.ahk`](lib/clipboard-history.ahk) to
  the PC and double-click it with AutoHotkey v2. That single file has no other dependencies.
  Run just one version at a time. Exit it from the tray to give Win+V back to Windows.

| In the picker | What happens |
| --- | --- |
| Type | Filter by text or type. Try `image` to find pictures. |
| Up, Down, mouse wheel, Page Up, Page Down | Move through the matches. Ctrl+Home and Ctrl+End jump to the ends. |
| Click a clip or press Enter | Put it back on the clipboard and send Ctrl+V to the original window. |
| Ctrl+Enter | Paste only the text, when available. |
| Ctrl+P | Pin or unpin the selected clip. |
| Delete | Remove the selected clip, including its saved pin if any. |
| Ctrl+Shift+Delete or Clear all | Remove all unpinned clips, including ones hidden by a search. |
| Esc, Win+V or clicking away | Close without pasting. |

**Pictures and formatting.** Copies can contain Unicode text, HTML, RTF, bitmaps and PNGs.
Copy the actual picture or use a screenshot tool. Copying a file in Explorer gives a file list,
which the script skips. Common 24-bit and 32-bit bitmaps get thumbnails. PNGs retain the
original bytes and get a bitmap fallback when the decoded image fits. Paste uses the original
data regardless of thumbnail size. An exact repeat moves to the top.

**Storage and privacy.** History starts when the script starts. It stays in memory until exit or
reload, except for pins. Pins are encrypted with Windows DPAPI for the current user under
`%LOCALAPPDATA%\ahk-gordon\pins`. Unpinning removes the saved file. Clearing this list
leaves the current system clipboard alone. The script has no sync or network calls. It skips
copies marked private with [Windows' clipboard exclusion flags](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats)
and marks its own pastes for exclusion. Other copies can include passwords. Use **Pause clipboard
history** in the tray before copying sensitive data. Windows' own history and cross-device sync
run independently if enabled. Check those settings separately on a work PC.

**Extending it.** The defaults are 25 items, 4 MiB per text clip, 48 MiB per picture clip and
160 MiB of clipboard data in total. The oldest unpinned items go first. If pins fill the history,
unpin or delete one to make room. Change the limits in `hotkeys.ahk` or at the top of the
standalone class. In the single file, `ClipboardClip.Read` chooses formats, `ClipboardHistory.Remember`
orders the list, and `Build` and `Action` define the controls and their behavior.

## Hotkeys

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

## Layouts: several windows at once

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
moved all at once, not one after the other. Details and every number: `docs/design.md` section 19,
*Measured*.

## Saved arrangements: put every window back

**Ctrl+Win+Alt+F5** saves where every open window is: its program, title, monitor, size and position (the
visible frame, to the pixel), whether it is maximized or minimized, and which window is in front of which.
**Ctrl+Win+Alt+F1** puts them all back. There are three slots.

All with **Ctrl+Win+Alt** held.

| Key | Does | Function |
| --- | --- | --- |
| F5 / F6 / F7 | save the open windows as arrangement 1 / 2 / 3 | `SnapSaveSlot(1)`, `(2)`, `(3)` |
| F1 / F2 / F3 | bring arrangement 1 / 2 / 3 back | `SnapRestoreSlot(1)`, `(2)`, `(3)` |

F4 is left out on purpose, so that a save key is never next to a restore key.

![Six windows arranged, saved with Ctrl+Win+Alt+F5](docs/screenshots/arrangement-1-saved.png)
*Saved: VS Code on the left half, Explorer in the top-right quarter, Character Map, Calculator, Notepad and
a console floating, Calculator active.*

![The same windows moved around, one maximized, one minimized](docs/screenshots/arrangement-2-scrambled.png)
*Moved and resized, Explorer maximized behind them, Calculator minimized.*

![After Ctrl+Win+Alt+F1 every window is back](docs/screenshots/arrangement-3-restored.png)
*Ctrl+Win+Alt+F1: every window back on its frame, in its stacking order, Calculator in front.*

![Notepad and Calculator closed; their spots hold Registry Editor and Font Viewer](docs/screenshots/arrangement-4-filled.png)
*Notepad and Calculator closed, Registry Editor and Font Viewer opened, then F1: the left spot
(Calculator's) gets Registry Editor, the leftmost taskbar button not in the arrangement, and Notepad's spot
gets the next one, Font Viewer. Registry Editor has the focus, as Calculator had.*

- **What is saved.** The windows Alt+Tab would show on the current virtual desktop, minimized ones
  included: no tool windows, dialogs, the desktop, the taskbar or the picker panel. Per window: program
  (exe), title, window class, the taskbar's app id, state, its place in the stacking order, the monitor
  (device name, hardware id, rectangle, work area) and the visible frame in physical pixels; for a
  maximized or minimized window the rectangle it goes back to. Which window was active.
- **How a window is found again**, best first, each open window used once: the same program and exactly
  the same title (the window it was, if that one still has it); the same window with another title now (it
  was never closed, also after a restart of the script: a browser whose tab changed); the same program and
  the closest title (an editor with another file open: most words in common); the same program. Programs that share an exe, such as Calculator and Settings, are told apart by
  their app id.
- **Where it goes.** Back on the same monitor, pixel for pixel. A monitor is recognised by its hardware id,
  else by its name and position (but never a monitor with another hardware id). When that monitor is gone, or its resolution, scale or taskbar changed, the
  rectangle is scaled proportionally onto the new work area (of the primary monitor when the old one is
  gone), so windows that shared an edge still share it.
- **States, stacking, focus.** A maximized window is maximized again on its monitor, a minimized one
  minimized (with its old restore rectangle), the others restored onto their frame in one move. The windows
  of the arrangement come to the front in their saved order, and the window that was active when you saved
  gets the focus and ends on top.
- **Closed programs.** A saved window that is not open any more leaves an empty spot. Going left to right
  through the **taskbar buttons**, the first window that is not already placed by this restore takes the spot
  (a minimized window counts too); the next spot gets the next one. The leftmost spot is filled first. No
  window left: the spot stays empty. A button that groups several windows gives them most recently used
  first. The taskbar is read through UI Automation, only when there is a spot to fill.
- **Not touched:** every window that is not part of the arrangement and not used to fill a spot keeps its
  place, size and state (it may end up behind the restored windows). Nothing is started: a closed program
  stays closed.
- **The file.** `saved-arrangements.ini` next to `main.ahk` (git-ignored): plain text you can read and
  edit; a hand edit is picked up at the next key. Each save keeps the previous file as
  `saved-arrangements.ini.bak`, the undo for a save pressed by mistake. Slots survive a restart of the
  script and of Windows.
- **Tooltips** say what happened: `Arrangement 1 saved: 6 windows`; `Arrangement 1: all 6 windows back in
  place`; `Arrangement 1: 4 of 6 windows back in place` with `2 empty spots filled from the taskbar`,
  `1 spot left empty` or `1 window could not be moved`; `Arrangement 3 is empty. Ctrl+Win+Alt+F7 saves one`;
  `Arrangement 3: none of its windows are open`. Holding a key saves or restores once.
- Square corners come back only for windows that were snapped by this script (square) when saved.

On the test VM a save takes 8 to 30 ms to the file written. A restore of six windows takes 75 to 130 ms from
the key press to the last window on its frame; eight windows with one to maximize, one to minimize and one to
bring back from minimized 200 to 270 ms; with two spots filled from the taskbar 175 to 180 ms, which includes
the first taskbar read after the script started (135 to 140 ms; later reads 40 ms). Bringing the windows to
the front and setting the focus take another 30 to 160 ms (the focus alone 25 ms, or 85 to 130 ms when
Windows refuses the quick ways and AutoHotkey's `WinActivate` has to do it); the whole press took 290 to
470 ms in that eight-window case. Details: `docs/layouts-save-design.md` section 17.

**Tested with one monitor only.** The monitor rules (another monitor gone, renumbered, moved, its resolution
changed) were tested with made-up monitor lists, not with two real monitors; Dan's three checks for a real
multi-monitor PC are in `docs/layouts-save-design.md` section 13 (M1 to M3).

## The layout picker: click where the window goes

**Ctrl+Win+Alt+Space** opens a small panel in the middle of the screen the active window is on. It shows
every layout as a miniature screen with the target area filled in; click one and the window you were in
snaps there, exactly as its hotkey would, and the panel closes.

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
  while it is open never hands a lone Alt release to your window (no key tips, no menu bar). The race of
  the section above applies to the picker key too: a program that sends Ctrl+Win+Alt+Space in one burst
  releases Alt into your window before the panel can take the keyboard, and Notepad then shows its badges.

On the test VM the panel is on the screen 35 ms after the key at 100% and 38 ms at 150% (medians of 106
openings; worst 81 and 65 ms), and a click puts the window on its cell in 38 / 40 ms (medians; worst
78 / 95 ms; by keyboard worst 102 ms). Details: `docs/picker-design.md` section 13.

## The shortcut editor: change the keys

**Ctrl+Win+Alt+S**, or **Edit shortcuts...** in the tray menu (a double-click on the tray icon does the
same), opens a window with every shortcut of this repo: what it does and its keys. Click one, press the new
keys, press **Apply**. The editor writes the new key into `hotkeys.ahk` and restarts the script.
Double-clicking `lib\shortcut-editor.ahk` does the same: it opens the window in the running `main.ahk`
(starting `main.ahk` first if it is not running) and exits. The editor itself always lives in `main.ahk`,
which owns the keys it changes.

![The list of shortcuts, grouped by feature](docs/screenshots/shortcuts-1-list.png)
*The list as it opens: the shared modifier first, then the Snapping group. Scrolled down come Layouts,
Layout picker, Saved arrangements, Clipboard history and Shortcut editor (44 rows in all). The key that differs between rows
is drawn bold.*

![The card while Ctrl and Win are held](docs/screenshots/shortcuts-2-capture.png)
*A click on Left half (or Enter): the card shows what you hold, here Ctrl and Win. The next key that is
not a modifier completes the shortcut. Left half was already changed to Ctrl+Win+Alt+Q, so the card also
offers Use default.*

![Win+D for Left third: a warning](docs/screenshots/shortcuts-3-warning.png)
*Win+D for Left third: Windows uses it, so the editor asks first. Enter (or Use it) takes it anyway, Esc
keeps the old key, another shortcut is judged again.*

![The layout picker given Ctrl+Win+Alt+P, ready to apply](docs/screenshots/shortcuts-4-apply.png)
*The end of the list. The layout picker now has Ctrl+Win+Alt+P (`changed`; the line under the list says
what it was). One change and no conflict, so Apply is on.*

![Dark theme, one row changed, two rows with the same keys](docs/screenshots/shortcuts-5-dark.png)
*Dark theme. Left half changed to Ctrl+Win+Alt+Q (the bar on the left, `changed`); Centre third given
Right third's keys, so both are marked `duplicate` and Apply stays off until one of them gets other keys.*

- **What it lists.** Only what `hotkeys.ahk` binds: `SnapModifier`, every row of `SnapKeys`,
  `SnapSplitKeys` and `SnapSaveKeys`, `SnapPickerKey`, `ClipboardHistoryKey` and its own `ShortcutEditorKey`. Not the keyboard
  keys of `keyboard-keys.ahk` (edit that file by hand), not other scripts, not other programs.
- **Pressing the new keys.** The whole shortcut is recorded as you press it, Win included. While the card
  is open the editor has the whole keyboard: no hotkey of this script fires, and Windows does not act on
  Win+D, Win+E or Win alone. Esc cancels. The keyboard is given back at once when you click outside the
  card or switch to another window, and after 15 seconds without a key.
- **The shared modifier** is the first row. Hold the new modifier keys and let go: every key that uses it
  moves at once (Ctrl+Alt+Shift turns Ctrl+Win+Alt+Left into Ctrl+Alt+Shift+Left). Shift alone is refused.
  A shortcut pressed with other modifiers than the shared ones is written with its own (`"^!q"` =
  Ctrl+Alt+Q, `"#e"` = Win+E, `"$F13"` = F13 alone) and does not follow the shared modifier.
- **Said before anything is saved.** Refused: Win+L and Ctrl+Alt+Delete (Windows keeps them for itself).
  Marked, Apply off until fixed: the same keys as another row (taking a key first and then giving the other
  row a new one is how two keys are swapped); a key name AutoHotkey does not know (a typo in the file).
  Asked first, Enter takes it: a shortcut Windows uses itself (a table of 154 from Microsoft's
  lists: Win+E, Win+Left, Alt+Tab, ...), Ctrl+Win+Alt+Shift (the Office key), no Ctrl, Win or Alt at all
  (the key would stop typing in every program), Ctrl or Alt alone (programs use those), a chord of
  `keyboard-keys.ahk` (`hotkeys.ahk` would take it and that keyboard key would stop working).
- **Apply** changes the quoted key of each changed line and nothing else: every other byte of
  `hotkeys.ahk` stays, comments, line endings and the column the actions start in included. The file as it
  was is kept as `hotkeys.ahk.bak` (git-ignored, one generation: your undo). AutoHotkey checks the new file
  (`/Validate`) before the restart. If it refuses it, or the restarted script fails while it starts, the
  old file is put back, the script runs with it, and the window says why in red (and says so if the old
  file could not be put back). A restarted script that is slow to load is waited for, up to 30 s. After a
  good restart a tooltip says `Shortcuts saved: 1 changed. The script was restarted.` A file saved with a
  byte order mark keeps it.
- **Cancel**, Esc, Alt+F4 or the close button write nothing; with changes the window asks first
  (`Discard 2 changes?`). **Reset all** puts every shipped key back, Delete on a row or **Use default** on
  its card puts back that one; all of them as pending changes, written only by Apply.
- **Lines it does not know.** A row written another way by hand (a key from a variable, a row over two
  lines) is listed read-only with the reason, and its line is never touched. If `SnapModifier` itself is
  written another way, the whole list is read-only. The editor never guesses.
- **Keyboard.** Up, Down, Page Up, Page Down, Home and End move; Enter (or Space, F2) changes the row;
  Delete puts its default back; Tab goes to the buttons; Ctrl+Enter applies; Esc closes.
- Same look as the layout picker: light or dark with Windows' app theme (`SnapPicker.Theme` forces one),
  drawn for the scale of its screen, sharp at 150% also after the scale changed under it.
- The comments in `hotkeys.ahk` describe the keys as shipped; the editor does not rewrite them.
  `hotkeys.ahk` is tracked by git, so an Apply shows up as a local change. Apply restarts the script, as the
  tray menu's Reload does: windows it snapped get their round corners back.

On the test VM the window is on the screen 30 to 40 ms after the key (medians of 10 openings at 100% and
150%; worst 62 ms). From the click on Apply to the restarted script running the new keys takes 0.44 to
0.64 s, of which AutoHotkey's check is about 180 ms. Not tested: a real keyboard (a Win+L or Ctrl+Alt+Delete sent by a program is not the real
one, so what a real one does during a capture is for Dan to try), two monitors. Details:
`docs/shortcut-editor-design.md`.

## Keyboard keys: the chords a QMK keyboard sends

Dan's QMK keyboards (an Ergodox Infinity and two RGBKB Sols) have a block of window keys that send chords
no ordinary keyboard has: F13 to F24 with Ctrl, Shift and Alt. `keyboard-keys.ahk` binds those chords to
the same actions as the keys above, so a window key on the keyboard snaps the active window, arranges a
layout or opens the layout picker. `hotkeys.ahk` keeps its own keys; both sets work at the same time.

On the keyboards F13 to F21 are a 3 x 3 block, and where a key sits in the block is where the window goes.
Three groups of modifiers share the block; F22 to F24 take what does not fit in it.

| Key (place in the block) | Ctrl+Shift+Alt | Ctrl+Shift | Shift+Alt |
| --- | --- | --- | --- |
| F13 (top left) | top-left quarter | top-left sixth | top two-thirds |
| F14 (top middle) | top half | top-centre sixth | top third |
| F15 (top right) | top-right quarter | top-right sixth | right two-thirds |
| F16 (middle left) | left half | left third | left fourth (25%) |
| F17 (centre) | the whole work area | centre third | centre half (50%) |
| F18 (middle right) | right half | right third | right fourth (25%) |
| F19 (bottom left) | bottom-left quarter | bottom-left sixth | left two-thirds |
| F20 (bottom middle) | bottom half | bottom-centre sixth | bottom third |
| F21 (bottom right) | bottom-right quarter | bottom-right sixth | bottom two-thirds |
| F22 | layout: top and bottom | layout: three columns | middle third |
| F23 | layout: left and right | layout: six-way (3 x 2) | layout: 25% \| 50% \| 25% |
| F24 | layout: four-way (2 x 2) | (free) | the layout picker (again: closes it) |

Every single-window snap, every layout and the picker has exactly one chord. Ctrl+Alt+F13 to F21 belong to
something else on the keyboards and are never bound here.

- **Change a key** by editing its row and restarting the script (tray menu, Reload). One row is
  `["^!+F13", SnapTopLeftQuarter],`: the key with its own modifiers (`^` Ctrl, `!` Alt, `+` Shift, `#`
  Win, each at most once, then one key name; no `$ * ~ < >`) and the bare name of the function it calls
  (`Snap<Layout>`, `SnapSplit<Layout>` or `SnapOpenPicker`). One row per line, nothing between the rows
  but blank lines and `;` comments.
- **Keymap Studio reads this file.** Dan's keymap editor shows such a key under its action's name ("Top
  Left Quarter", the function's name without `Snap`) with a small picture of where the window goes, which it
  draws from the layout tables in `lib\snap.ahk` and `lib\snap-split.ahk`. It reads the files line by line,
  so keep the row shape of the three tables (the FORMAT note at the top of `keyboard-keys.ahk` says what it
  accepts); a row it cannot read is an error there, never a wrong picture. The Studio reads its own clone of
  this repository: after a change here is merged, pull that clone (its README, "Service shortcuts").
- **The Studio reads the committed files only.** It cannot see the `hotkeys.ahk` of a given PC, which the
  shortcut editor changes on that PC and which may never be committed. So when `hotkeys.ahk` on a PC has
  taken one of these chords (the next point), the Studio still shows that key with the snap's name and
  picture, while on that PC the key does what `hotkeys.ahk` says.
- **A chord `hotkeys.ahk` already uses** stays `hotkeys.ahk`'s: the keyboard row is skipped and a tooltip
  at start names it. The shortcut editor warns before it gives one of its rows a keyboard chord, and keeps
  warning about a row that has one, also after the restart that made the keyboard row skipped.
- **A mistake in the file** (a key without its own modifiers, a function that is not a snap, a layout or
  the picker, the same chord twice) shows AutoHotkey's error box at start, naming the row; no keyboard key
  is bound, and the keys of `hotkeys.ahk` still work. The shortcut editor never writes this file, and
  `main.ahk` includes it after `hotkeys.ahk`, so a mistake here that only shows while the script starts
  (all of the above) never makes the editor undo an Apply to `hotkeys.ahk`. A mistake that stops
  AutoHotkey from reading the file at all (a missing quote or bracket) is different: before it restarts the
  script, the editor has AutoHotkey check the whole script (`/Validate`), that check fails, and the editor
  puts the old `hotkeys.ahk` back and does not restart. Its red banner then names this file and quotes
  AutoHotkey's error with its line (`AutoHotkey does not accept keyboard-keys.ahk, so hotkeys.ahk was put
  back as it was: keyboard-keys.ahk (25): ...`). Fix the mistake here and apply again.
- The keyboard keys are not in the shortcut editor's list and not in the picker's footer hints.
- The Alt release race of *Hotkeys* above applies to the Shift+Alt and Ctrl+Shift+Alt chords: a keyboard
  sends the whole chord in a few milliseconds, so Notepad may now and then show its access-key badges after
  one of them (press Esc).

On the test VM, with the chords sent by another program through a running `main.ahk`, every one of the 28
snap chords put Notepad and Explorer exactly on their cells (medians 8 and 5 ms, worst 42 ms), the six
layout chords filled the screen as Ctrl+Win+Alt+1 to 6 do, and Shift+Alt+F24 opened and closed the picker.
Held down past the keyboard's auto-repeat delay, a layout chord arranges once and Shift+Alt+F24 opens the
picker once and leaves it open (before this was fixed, every repeat of F24 opened or closed it again). The
VM's keyboard cannot hold F24 down, so the test marks the key as physically down itself (`test/README.md`,
`picker-keys.ahk hold`). Not tested: the real keyboards themselves.

## Scripts and the Update key

Besides the snapping, `main.ahk` runs small scripts, one per file in `scripts\`, each bound to a chord that a
key of Dan's QMK keyboards sends (Ctrl+Shift+Win+F13 and the like). Most are written by Keymap Studio's AHK
forge: Dan describes a script in the Studio ("pause whatever is playing in Chrome"), an AI writes it and a test
for it, the test runs on the Windows test VM, and the forge merges it into `main` and puts its chord on the key
Dan chose. The convention, the exact file formats and the test contract are in
[`scripts/README.md`](scripts/README.md).

- `scripts\<Name>.ahk`: one function `Script_<Name>`, with four header lines (label, description, request, test
  level) that the Studio shows.
- `script-keys.ahk`: one `#Include` line and one table row (`["^+#F13", Script_PauseChrome],`) per script;
  `main.ahk` includes it last. Each row is bound on its own (`lib\script-keyboard.ahk`): a row whose chord
  `hotkeys.ahk` or `keyboard-keys.ahk` already uses, or that is wrong, is skipped and named in a tooltip at
  start, and the other rows still work. An error inside a script shows as a tray notification ("PauseChrome
  failed: ..."), never as AutoHotkey's error box.
- The 35 window-snap rows of `keyboard-keys.ahk` are not touched by any of this.

**The Update key: Ctrl+Shift+F24** (also the tray item "Update from GitHub"; in the Studio "Update AHK
scripts"). Nothing new reaches this PC until it is pressed: there is no check at start and no timer. It
(`lib\update.ahk`):

1. runs git hidden (`C:\Program Files\Git\cmd\git.exe`, else `git.exe` on PATH), in this folder, which must be
   a clone of ahk-gordon on `main`;
2. `git fetch origin main` (60 s at most); already there: "Already up to date (9f2a1b0)." and nothing else;
3. fast-forwards only: uncommitted edits to files the update does not touch stay (an Apply of the shortcut
   editor changes `hotkeys.ahk`, which forge scripts never touch); an edit to a file the update changes, or
   commits of this clone's own, refuse the update and nothing changes. Never a stash, never `reset --hard`;
4. has AutoHotkey check the new version (`/Validate` of `main.ahk`, 30 s; a load-time warning counts as an
   error); refused: `git reset --keep` back to the old commit, "The new version does not load (...), so the
   update was undone. Still on <old>.";
5. writes `update.last` (git-ignored: the old and new commit and the new commits' subjects) and restarts the
   script (`Reload()`, the same AutoHotkey executable, so UI Access is kept);
6. the new version, 3 s after a clean start, deletes `update.last` and shows "Updated to <sha>" with the
   subjects ("Add script: Pause Chrome"). If instead it does not load, or throws or exits while it starts, the
   update is undone the same way (`git reset --keep`) and the old version restarts and says so; this is the
   shortcut editor's restart safety applied to the update. If the undo itself fails (a locked file), a message
   box says so and gives the exact `git reset --keep` command to run by hand.

Failures are a message box (title "AHK update", closes itself after 60 s): Git for Windows missing, not a clone
on `main`, GitHub not reachable, local changes in the way, commits of the clone's own, the new version not
loading. The PC's clone must be able to `git pull` without a prompt (Git Credential Manager signed in).
**The first time**, this key does not exist yet on a PC: pull once by hand (`git pull` in this folder, then
Reload from the tray menu).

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
- Keyboard keys: `#Include lib\snap-keyboard.ahk`, then `KeyboardKeysBind([["^!+F13", SnapTopLeftQuarter],
  ...])` binds keys that each carry their own modifiers to snaps, layouts or `SnapOpenPicker` (opens or
  closes the picker). Call it after the other bind functions: a chord they bound is skipped
  (`SnapKeyboard.Skipped`, and `Shortcut.KeyboardSkipped` for the shortcut editor); the chords it bound are in
  `Shortcut.Keyboard`.
- Saved arrangements: `#Include lib\snap-save.ahk`, then `SnapSaveSlot(n)` and `SnapRestoreSlot(n)`;
  `SnapSaveBind(modifier, [[key, "save" | "restore", slot], ...])` binds keys. `SnapSave.File` is the slot
  file, `SnapSave.Notify := false` turns the tooltips off; `SnapSave.Last` holds the latest result (which
  window went where, matched how).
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
The full specification is [`docs/design.md`](docs/design.md).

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

## Tests

Everything runs on the Windows 11 test VM (`winvm`, see `~/.claude/windows-vm.md`) from the host:

```bash
winvm up
winvm lock -- test/vm.sh run clipboard-test.ahk        # formats, privacy, pins, limits, paste
winvm lock -- test/vm.sh run clipboard-images.ahk      # standalone picture pin, restart, thumbnail and pasted pixels
winvm lock -- bash -c 'trap "test/vm.sh main-stop" EXIT; test/vm.sh main && test/vm.sh run clipboard-keys.ahk'
test/run-all.sh                 # the whole plan at 1280x800, 1360x768, 1219x711 (docked bars), 1920x1080 at 150% and 125%
test/run-all.sh D1              # one display only
TIMEOUT=900 test/vm.sh run snap-test.ahk 8 display=D1        # one scenario
TIMEOUT=900 test/vm.sh run snap-test.ahk tiling display=D1   # every tiling scenario
test/vm.sh main && test/vm.sh run picker-keys.ahk all regedit # the picker through its real hotkey, mouse and keys
test/vm.sh main && TIMEOUT=600 test/vm.sh run split-keys.ahk all tag=D1   # the six layouts through Ctrl+Win+Alt+1..6
test/vm.sh main && TIMEOUT=900 test/vm.sh run save-keys.ahk all tag=D1    # saved arrangements through Ctrl+Win+Alt+F1..F7
test/vm.sh main && test/vm.sh run save-keys.ahk shots                       # the pictures above, into C:\ahk-gordon\out
test/vm.sh main && TIMEOUT=900 test/vm.sh run editor-keys.ahk all            # the shortcut editor: real window, Apply, restart, roll-backs
test/vm.sh main && test/vm.sh run editor-keys.ahk shots                      # its pictures, into C:\ahk-gordon\out
test/vm.sh run editor-test.ahk all                                           # its reader, writer and warnings in process
test/vm.sh run keyboard-test.ahk all                                         # keyboard-keys.ahk: the table, its format, the binder
test/vm.sh run script-keys-test.ahk                                          # script-keys.ahk and scripts\: format, table, binder
bash test/forge-check.sh PauseChrome                                         # one script's whole ladder (scripts/README.md)
bash test/update-test.sh                                                     # the Update key: a real clone, remote and restarts
bash test/update-test.sh <sha>                                               # the same over the real history <sha>..HEAD
test/vm.sh main && test/vm.sh run snap-keys.ahk keys=keyboard notepad        # the 28 keyboard snap chords through main.ahk
test/vm.sh main && TIMEOUT=600 test/vm.sh run split-keys.ahk layouts keys=keyboard tag=D1   # the six layouts by their keyboard chords
TIMEOUT=600 test/vm.sh run save-test.ahk all                                 # saved arrangements in process: matching, monitors, file, ToRect
TIMEOUT=600 test/vm.sh run picker-test.ahk pixels tag=D1      # every picker screen and state, pixel for pixel
```

`test/run-all.sh` exits non-zero if any scenario fails: any gap or overlap pixel, any frame not on its
cell, any snap of 400 ms or more, desktop showing inside a window's frame, Notepad's access-key badges
after a hotkey, a layout key that takes the wrong windows, puts one in the wrong place, moves the focus or
takes 400 ms or more to the last window, a restored arrangement with any frame off by a pixel, a wrong
state, stacking or focus, a wrong fill, or 400 ms or more to the last window, a shortcut editor that
lists a key wrongly, changes more than the key's own line, leaves the old key working or the new one not,
misses a warning, writes on Cancel, or does not put the file back when AutoHotkey refuses it. Screenshots of every measured layout (over a magenta and a green
backdrop) and the JSON output land in `test/artifacts/run-<stamp>/` (git-ignored).

To look at a layout yourself, run one scenario in show mode: it snaps the windows through the library,
leaves them there and keeps the script alive (so they stay square-cornered) until stopped.

```bash
test/vm.sh bg snap-test.ahk 8 show=1               # scenario 8, step 1 (six sixths), real wallpaper behind
test/vm.sh shot sixths                             # -> test/artifacts/sixths.png
test/vm.sh bg snap-test.ahk 8 show=1 backdrop      # same over the loud magenta backdrop (green: backdrop=green)
test/vm.sh bg snap-test.ahk 8 show=1 border=757575 # with opaque window borders
test/vm.sh run snap-test.ahk stop                  # end it (corners restored)
```

The picker has the same kind of show mode: it opens the panel on a test window in a given state and leaves
it on the screen.

```bash
test/vm.sh bg picker-test.ahk show=first            # the first screen (theme=dark for the dark one)
test/vm.sh bg picker-test.ahk show=grid:Sixths:2,2  # the sixths grid with the bottom-centre cell under the pointer
test/vm.sh run picker-test.ahk stop
```

The scenarios, their steps, how gap and overlap are measured, and what a seam looks like up close
are in [`test/README.md`](test/README.md).

Not covered by any test: Windows 10, more than one monitor and mixed DPI (saved arrangements: the
monitor rules only with made-up monitor lists; a taskbar on another edge, taskbar overflow and secondary
taskbars, the display changed between save and restore) (bitmap-shrunk windows are
tested by lowering the scale under open windows; a real second monitor with a lower scale was not tried), a non-elevated script
against elevated windows (UAC is off on the VM), Chrome, Firefox, Office, Qt and Java apps, dark theme,
an auto-hide taskbar, a real (not synthetic) keyboard. Scales above 150% were measured by hand for the
see-through line only (125% to 300%), not by the test plan.
