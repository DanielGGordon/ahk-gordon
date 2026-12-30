# Save and restore window arrangements

[← All shortcuts](../../README.md)

[Window shortcuts](README.md)

**Ctrl+Win+Alt+F5** saves where every open window is: its program, title, monitor, size and position (the
visible frame, to the pixel), whether it is maximized or minimized, and which window is in front of which.
**Ctrl+Win+Alt+F1** puts them all back. There are three slots.

All with **Ctrl+Win+Alt** held.

| Key | Does | Function |
| --- | --- | --- |
| F5 / F6 / F7 | save the open windows as arrangement 1 / 2 / 3 | `SnapSaveSlot(1)`, `(2)`, `(3)` |
| F1 / F2 / F3 | bring arrangement 1 / 2 / 3 back | `SnapRestoreSlot(1)`, `(2)`, `(3)` |

F4 is left out on purpose, so that a save key is never next to a restore key.

![Six windows arranged, saved with Ctrl+Win+Alt+F5](../../docs/screenshots/arrangement-1-saved.png)
*Saved: VS Code on the left half, Explorer in the top-right quarter, Character Map, Calculator, Notepad and
a console floating, Calculator active.*

![The same windows moved around, one maximized, one minimized](../../docs/screenshots/arrangement-2-scrambled.png)
*Moved and resized, Explorer maximized behind them, Calculator minimized.*

![After Ctrl+Win+Alt+F1 every window is back](../../docs/screenshots/arrangement-3-restored.png)
*Ctrl+Win+Alt+F1: every window back on its frame, in its stacking order, Calculator in front.*

![Notepad and Calculator closed; their spots hold Registry Editor and Font Viewer](../../docs/screenshots/arrangement-4-filled.png)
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
470 ms in that eight-window case. Details: [layouts-save-design.md](../../docs/layouts-save-design.md) section 17.

**Tested with one monitor only.** The monitor rules (another monitor gone, renumbered, moved, its resolution
changed) were tested with made-up monitor lists, not with two real monitors; Dan's three checks for a real
multi-monitor PC are in [layouts-save-design.md](../../docs/layouts-save-design.md) section 13 (M1 to M3).
