# Saved arrangements: design

Written 2026-11-18 for stock AutoHotkey v2.0 (v2.0.30 on the test VM), on top of the snapping library
([`design.md`](design.md)) and the multi-window layouts (its section 19). This is the build specification
of "save where every window is, bring them all back".

**Status: built and tested on the VM** (`scripts/windows/snap-save.ahk`, `scripts/windows/taskbar.ahk`, `Snap.ToRect`). Section 12
lists what the design stage measured, section 17 what the build changed and measured. Where the two
disagree, section 17 wins.

**Browser update.** [Chrome and Firefox](../scripts/windows/arrangements.md#chrome-and-firefox)
extend the original rules below. Version 1 accepts an optional `page=` field containing a
DPAPI-protected active URL. A restore matches these entries by browser and exact URL before
any other matching. [browser-pages.ahk](../scripts/windows/browser-pages.ahk) can start those
browsers and waits for missing pages before placement. Unresolved page slots stay empty.
The original timing measurements cover arrangements without page launches.

In short:

- **Ctrl+Win+Alt+F5 / F6 / F7** save the windows that are open now into slot 1 / 2 / 3.
  **Ctrl+Win+Alt+F1 / F2 / F3** bring slot 1 / 2 / 3 back. A tooltip says what happened, both ways.
- A save records, per window: program, title, class, state (normal, maximized, minimized), stacking order,
  monitor and the visible frame in physical pixels. The three slots live in one readable text file next
  to `main.ahk` and survive a restart of the script and of Windows.
- A restore finds each saved window among the open ones (same window, then same title, then closest
  title, then same program), puts every one back on its frame, pixel for pixel, on its monitor, in its
  state and stacking order, and gives the focus to the window that had it.
- A saved window that is no longer open leaves a **blank spot**. It is filled with the first window, going
  left to right through the taskbar's buttons, that this restore has not already used. No window left:
  the spot stays empty.
- Windows that are not part of it are not touched.
- Target: every window on its final frame under 400 ms after the key.

## 1. What Dan asked for

His words, 2026-11-18:

> Make an ahk script that will save the current configuration of windows - by app name, title name - and
> then a shortcut would bring all those windows back to the same positions/size, and on the same monitors.
> Can save up to 3x configurations. Apps that are not found (b/c they were closed) should be auto filled
> with another window (can be random, but look at the apps on the bottom, go left to right, find the first
> window that isn't already showing and use that for the blank spot). Feel free to rely on the pixel
> perfect snapping tool we made earlier if you need to. Make a PR when done, readme should have
> screenshots.

## 2. Words

Words from `design.md` are used unchanged: **frame** (the visible frame, `DWMWA_EXTENDED_FRAME_BOUNDS`,
physical pixels), **rect** (`GetWindowRect`), **work area**. New words:

- **arrangement**: what one save records: the windows, where and how each one was, and the monitors.
  "Layout" already means one window's position (`Snap.Layouts`) and, in the README, a multi-window layout,
  so this feature needs its own word. Dan's "configuration".
- **slot**: one of the three places an arrangement is kept: 1, 2, 3.
- **entry**: one saved window of an arrangement.
- **live window**: a window that is open now.
- **match**: the live window that stands for an entry.
- **blank spot**: an entry with no match that was on the screen when saved (normal or maximized).
- **fill**: the live window that takes a blank spot.
- **ordinary window**: a window for which `Snap.Eligibility(hwnd, true)` is `""` or `"minimized"`: what
  Alt+Tab shows on the current virtual desktop, minimized ones included. No tool windows, no owned
  dialogs, not the desktop, the taskbar or the picker panel, no frameless windows.

In the code: `scripts/windows/snap-save.ahk`, class `SnapSave`. In the README and the tooltips: "arrangement".

## 3. Hotkeys

All under the existing `SnapModifier` (Ctrl+Win+Alt). Shift is never added.

| Key | Does | Function |
| --- | --- | --- |
| F1 / F2 / F3 | bring arrangement 1 / 2 / 3 back | `SnapRestoreSlot(1)`, `(2)`, `(3)` |
| F5 / F6 / F7 | save the open windows as arrangement 1 / 2 / 3 | `SnapSaveSlot(1)`, `(2)`, `(3)` |

F4 is left free on purpose: it is the gap between "back" and "save" on the keyboard, so a save is never the
neighbour key of a restore. Measured on the VM (section 12): all six chords reach a script, and with no
script running Windows 11 does nothing with them.

`hotkeys.ahk` gets one section, in the style of the others:

```ahk
; ---- saved arrangements ----------------------------------------------------
; Save where every window is (three slots) and bring them all back (docs/layouts-save-design.md).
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
```

`SnapSaveBind` registers each row as the layout keys are registered (`SnapSplitBind`): buffered (`"B"`),
Critical to the end of the thread, and with the held-key guard (`SnapSplit.Held` / `Released` and the
`~*<key> up` hotkey), so a held key saves or restores once, not once per key repeat.

A restore or save key pressed while the picker panel is open closes the panel first (the foreground
window goes through `Snap.Resolve`, as in `SnapSplit.Apply`). The panel is never saved: it is in
`Snap.Exclude`.

### Tooltips

One tooltip per press, ToolTip number 20 (the snap library's, so the summary replaces any per-window
message of the same press), shown 2.5 s. `SnapSave.Notify := false` turns them off. The exact texts (the
tests read them):

| Case | Text |
| --- | --- |
| saved | `Arrangement 2 saved: 7 windows` (`1 window`); with more than one monitor in it: `... 7 windows on 2 monitors` |
| saved over an earlier one | the same, plus a second line `Replaced the one from 2026-11-18 14:02` |
| nothing to save | `Arrangement 2 not saved: no windows open` (the slot keeps what it had) |
| file cannot be written | `Arrangement 2 not saved: cannot write <path>` (kept in memory until the script ends) |
| restored, every entry matched | `Arrangement 2: all 7 windows back in place` |
| restored, some not open | `Arrangement 2: 5 of 7 windows back in place`, then one line per thing that applies: `2 empty spots filled from the taskbar` (`1 empty spot filled ...`), `1 spot left empty`, `1 window could not be moved`, `Taskbar not readable: filled with the most recent windows` |
| slot empty | `Arrangement 2 is empty. Ctrl+Win+Alt+F6 saves one` (the save key of that slot from the bind table; without one: `Arrangement 2 is empty`) |
| none of its windows open and nothing to fill with | `Arrangement 2: none of its windows are open` |

"Back in place" counts the matched entries, also those that were already in place and those put back
minimized. A matched window that could not be moved (not responding, elevated) is not counted there but in
its own line.

## 4. The file

One file holds the three slots: `SnapSave.File`, by default `saved-arrangements.ini` beside `main.ahk`
(`A_ScriptDir`). The environment variable `SNAP_SAVE_FILE`, read at `Init`, overrides it (the tests use
it). `.gitignore` gets `/saved-arrangements.ini` and `/saved-arrangements.ini.bak`.

UTF-8 without a byte-order mark, lines ending in CR LF, INI-like. It is read and written by the script's own
few lines of parsing, not by `IniRead` / `IniWrite`: those read a UTF-8 file as ANSI (window titles are
Unicode: Edge's title on the VM contains U+200B) and rewrite the whole file once per key.

```ini
; ahk-gordon saved arrangements (scripts\windows\snap-save.ahk). Rectangles are left,top,width,height in physical
; pixels of the whole desktop. You may edit this file; comments are not kept by the next save.
version=1

[slot 1]
saved=2026-11-18 14:02:11
active=1
monitors=2
windows=3

[slot 1 monitor 1]
name=\\.\DISPLAY1
id=\\?\DISPLAY#DEL41B8#5&2a1b3c4d&0&UID4353#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}
primary=1
rect=0,0,2560,1440
work=0,0,2560,1392
dpi=96

[slot 1 monitor 2]
name=\\.\DISPLAY2
id=\\?\DISPLAY#GSM5B09#5&2a1b3c4d&0&UID4357#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}
primary=0
rect=2560,0,1920,1080
work=2560,0,1920,1032
dpi=96

[slot 1 window 1]
exe=Code.exe
title=main.ahk - ahk-gordon - Visual Studio Code
class=Chrome_WidgetWin_1
app=Microsoft.VisualStudioCode
state=normal
monitor=1
frame=0,0,1280,1392
square=1
hwnd=0x10518
pid=7340

[slot 1 window 2]
exe=msedge.exe
title=Inbox (3) - Gmail - Personal - Microsoft Edge
class=Chrome_WidgetWin_1
app=MSEdge
state=maximized
monitor=2
restore=2700,100,1200,800
hwnd=0x10490
pid=5112

[slot 1 window 3]
exe=Notepad.exe
title=todo.txt - Notepad
class=Notepad
app=Microsoft.WindowsNotepad_8wekyb3d8bbwe!App
state=minimized
monitor=1
restore=300,200,900,700
maxOnRestore=0
hwnd=0x1034E
pid=9024
```

Rules of the format:

- A line is `; comment`, `[section]`, `key=value` or empty. The value is everything after the first `=`,
  with spaces and tabs trimmed at both ends. Titles may contain `=`, `;` and `[`.
- Sections: `[slot N]`, `[slot N monitor M]`, `[slot N window K]`, N = 1 to `SnapSave.Slots` (3). A slot
  with no `[slot N]` section is empty.
- Window sections are numbered in stacking order: window 1 was on top.
- Keys the reader does not know are ignored. A window section without `exe`, or without `frame` (state
  normal) or `restore` (maximized, minimized), is dropped; a rectangle that is not four integers with
  width and height above 0 counts as missing. `monitor` that names no monitor section: the primary one of
  the slot. A file that cannot be read at all, or has no `version=1`: three empty slots, and the next save
  first copies it to `<file>.bad`.
- A title's CR and LF are written as spaces.

Keys of a window section:

| Key | Meaning |
| --- | --- |
| `exe` | process name (`WinGetProcessName`), e.g. `Code.exe`; `ApplicationFrameHost.exe` for a UWP app |
| `title` | the window title at save time |
| `class` | the window class |
| `app` | the app id of section 7 (`Taskbar.AppId`), or empty. Tells apart apps that share an exe (Calculator and Settings are both `ApplicationFrameHost.exe`) |
| `state` | `normal`, `maximized` or `minimized` |
| `monitor` | number of the slot's monitor section the window was on: `MonitorFromWindow` (nearest); for a minimized window the monitor of its `restore` rectangle |
| `frame` | state normal only: the visible frame (`Snap._ReadFrame`, so the painted frame of a bitmap-shrunk window) |
| `restore` | maximized and minimized only: the rect (not the frame) the window goes back to when un-maximized or restored: `rcNormalPosition` of `GetWindowPlacement`, converted from workspace to desktop coordinates as `Snap._LeavePlacement` does in the other direction (plus the work area's offset inside its monitor; not for `WS_EX_TOOLWINDOW`) |
| `maxOnRestore` | minimized only: 1 when the window was maximized before it was minimized (`WPF_RESTORETOMAXIMIZED`) |
| `square` | 1 when the window was a snapped window of this script with squared corners (`Snap.Tracked` has it with `squared`, and its frame is still the tracked frame). The restore squares the corners of such a window again and leaves the corners of every other window alone |
| `hwnd`, `pid` | the window handle and process id. They mean something only until the window closes; section 6.1 says how they are checked |

The monitor's work area is in the file, so the position of a frame relative to its work area is not
written a second time: it is `frame` minus `work`, computed at restore time (section 6.2). Two numbers for
one fact would let a hand edit make them disagree.

**Writing.** A save rebuilds the whole text from memory (the other two slots unchanged), writes it to
`<file>.tmp` and moves that over the file (`FileMove`, overwrite). Before that, an existing file is copied
to `<file>.bak`: one generation back, the undo for a save pressed by mistake (rename it over the file).
**Reading.** At `Init`, and before a save or restore when the file's modification time or size is not what
the script last read or wrote (a hand edit is picked up without a restart). A restore does no other file
work.

## 5. Saving (`SnapSave.Save(slot)`)

1. Critical, physical pixels (`Win32.EnterPhysical`), the Alt mask once (`Snap._MaskMenu`), as
   `SnapSplit.Apply` does.
2. **The monitors**: `EnumDisplayMonitors`, sorted by left edge, then top edge, numbered from 1. Per
   monitor: `name` (`MONITORINFOEXW.szDevice`), `id` (`EnumDisplayDevicesW(name, 0, dd,
   EDD_GET_DEVICE_INTERFACE_NAME)`: `DeviceID`, the monitor's hardware path; empty when the call gives
   none, as in a Remote Desktop session), `primary`, `rect`, `work`, `dpi` (`GetDpiForMonitor`).
3. **The windows**: every top-level window from `GetTopWindow` down (`GW_HWNDNEXT`) that is an ordinary
   window (section 2). That order is the stacking order; always-on-top windows come first by themselves.
   Per window the keys of section 4. A window that does not answer is saved like any other: nothing here
   waits for the app (`GetWindowRect`, the DWM frame, `GetWindowPlacement`, `WinGetTitle` do not).
4. **The active window**: `GetForegroundWindow` through `Snap.Resolve`; if it is not an entry, its root
   owner (`GA_ROOTOWNER`: an active dialog counts for its window). `active` = that entry's number, 0 when
   it is none (the desktop was active).
5. No ordinary window at all: nothing is written, the slot keeps what it had, the tooltip says so.
6. Otherwise the slot is replaced in memory and the file written (section 4). Nothing moves, nothing is
   activated.
7. Result: `SnapSave.Last` and the return value `{action: "save", slot, status: "saved" | "none" |
   "write-failed", windows: n, monitors: m, replaced: "" | the earlier `saved` time, ms}`; one JSON line in
   `SnapSave.LogFile`; the tooltip.

Windows on another virtual desktop are cloaked, so they are not saved (and never matched or used as a
fill). There is no limit on the number of windows.

## 6. Restoring (`SnapSave.Restore(slot)`)

The steps, then each in detail.

1. Critical, physical pixels, the Alt mask once, `Snap._maskOff` for the duration (as `SnapSplit.Apply`).
   The foreground window through `Snap.Resolve` (closes the picker panel).
2. The slot (reloaded if the file changed). Empty: tooltip, status `empty`, nothing else.
3. The live monitors (as in section 5 step 2) and the live ordinary windows in stacking order, each with
   exe, title, class, app id, state and `IsHungAppWindow`.
4. **Match** entries to live windows (6.1).
5. **Target** of every matched entry: the live monitor and the rectangle there (6.2).
6. **Blank spots**: if there is at least one and at least one live window is unmatched, read the taskbar
   and assign fills (6.3). Without a blank spot the taskbar is not read.
7. **Move** every window that is not already in its state on its rectangle, all at once (6.4).
8. **Stacking and focus** (6.5).
9. Result, log line, tooltip (6.6).

### 6.1 Matching

Input: the entries in file order (stacking order, top first) and the live ordinary windows in stacking
order (top first). Each live window is the match of at most one entry. The tiers run one after the other
over the entries still unmatched and the live windows still unused:

| Tier | `how` | A live window matches an entry when | Among several |
| --- | --- | --- | --- |
| 1a | `hwnd` | it is the same window (the entry's `hwnd` and `pid`, the same exe and class) and has the same title | (at most one) |
| 1b | `title` | same app, and the same title | same class first, then the higher live window |
| 1c | `hwnd` | it is the same window, with another title now | (at most one) |
| 2 | `similar` | same app, and title similarity above 0 | pairs taken best first: higher similarity, then same class, then the earlier entry, then the higher live window |
| 3 | `app` | same app | same class first, then the earlier entry, then the higher live window |

- **Same app**: the exe names are equal (without regard to case), and if both app ids are non-empty they
  are equal. An empty app id on either side (a file saved where the id could not be read) leaves the exe
  alone to decide.
- **Same title**: equal after trimming spaces and tabs at both ends; case matters.
- **Title similarity**: both titles lower-cased (`StrLower`) and cut into words, a word being a longest run
  of letters and digits (`[\p{L}\p{N}]+`). With `c` the number of words the two have in common, counted
  with repeats (a word that is twice in both counts twice), similarity = `2 * c / (words of A + words of
  B)`, 0 when either has no word. Examples the tests use:

  | Saved title | Live title | Words | Common | Similarity |
  | --- | --- | --- | --- | --- |
  | `main.ahk - ahk-gordon - Visual Studio Code` | `hotkeys.ahk - ahk-gordon - Visual Studio Code` | 7, 7 | 6 | 12/14 = 0.857 |
  | `main.ahk - ahk-gordon - Visual Studio Code` | `index.ts - webapp - Visual Studio Code` | 7, 6 | 3 | 6/13 = 0.462 |
  | `Inbox (3) - Gmail - Google Chrome` | `Inbox (12) - Gmail - Google Chrome` | 5, 5 | 4 | 8/10 = 0.8 |
  | `Untitled - Notepad` | `notes.txt - Notepad` | 2, 3 | 1 | 2/5 = 0.4 |
  | `Calculator` | `` (empty) | 1, 0 | 0 | 0 |

The title decides first, as Dan asked ("by app name, title name"): two Explorer windows that swapped
folders since the save go where their folders were, not where their handles were. Among several windows
with the saved title the entry's own window wins (tier 1a), so two windows with one title each get their
own place back. Tier 1c is what keeps the common case exact when a title changed: a browser window whose
tab changed since the save is still the same window, and is found before any similar title. Handles are
reused by Windows after a window closes, hence the check of `pid`, exe and class; after a restart of
Windows tiers 1a and 1c find nothing and the titles decide. Tiers 2 and 3 are Dan's "closest title" and
"same app": a similarity of 0 still matches, last. (Review fix: the build had the same window first, before
the title, and so put a window back by its handle where another window now showed its saved title.)

Tier 2 takes pairs best first over all entries at once, not entry by entry: with two VS Code windows saved
as `main.ahk - ahk-gordon` and `index.ts - webapp`, and now showing `hotkeys.ahk - ahk-gordon` and
`app.ts - webapp`, each goes to its own project whichever was saved first.

The matching is one pure function, `SnapSave.Match(entries, live)`, of plain records (`{exe, title, class,
app, hwnd, pid}`), returning for each entry the index of its live window or 0, and the tier. The tests call
it with tables and no windows.

### 6.2 Where a window goes: monitors

For each entry, the live monitor that stands for the entry's saved monitor, first rule that finds one
(`SnapSave.MapMonitor(savedMonitor, liveMonitors)`, pure; returns the monitor and `how`):

| `how` | The live monitor with |
| --- | --- |
| `id` | the same `id`, when the saved one is not empty |
| `name+rect` | the same `name` and the same `rect` |
| `rect` | the same `rect` (Windows can renumber `\\.\DISPLAYn` after docking; the place on the desktop stays) |
| `name` | the same `name` |
| `primary` | none of these: the primary monitor |

A live monitor whose `id` is known and differs from the saved monitor's known `id` is another monitor: the
`name+rect`, `rect` and `name` rules pass it over. So when monitor B is unplugged and Windows moves monitor C
into B's old place on the desktop, B's windows go to the primary, not onto C. (Review fix: the build let
the rectangle rule take C.)

Then the rectangle (`frame` or `restore`):

- **The live monitor's work area equals the saved one** (`work` equal in all four numbers): the saved
  rectangle, unchanged, in desktop coordinates. Also for a frame that hung over the edge of the screen or
  onto the next monitor: it is put back as it was.
- **Otherwise** (the monitor is gone, or its resolution, scale, position or taskbar changed): the
  rectangle is mapped proportionally from the saved work area `a` onto the live work area `b`
  (`SnapSave.MapRect(r, a, b)`, pure), every edge on its own:

  ```
  X(x) = b.l + Floor((x - a.l) * b.w / a.w + 0.5)        left and right edge
  Y(y) = b.t + Floor((y - a.t) * b.h / a.h + 0.5)        top and bottom edge
  ```

  (`/` is true division, `Floor` rounds down also below zero.) An edge on the saved work area's edge lands
  on the live work area's edge, and two windows that shared an edge still share it. Then the mapped
  rectangle is brought inside `b`: made no larger than `b`, and shifted, not resized, until it lies within
  it.

  | Saved monitor work area | Live work area | Saved rectangle | Mapped |
  | --- | --- | --- | --- |
  | 2560,0,1920,1032 (gone) | 0,0,2560,1392 (primary) | 2560,0,960,1032 (its left half) | 0,0,1280,1392 |
  | 2560,0,1920,1032 (gone) | 0,0,2560,1392 | 2700,100,801,601 | 187,135,1068,811 |
  | 2560,0,1920,1032 (gone) | 0,0,2560,1392 | 4000,100,580,400 (100 px past its right edge) | 1920,135,773,539 mapped, then shifted to 1787,135,773,539 |
  | 0,0,1280,752 | 0,0,1360,720 (resolution changed) | 640,0,640,376 (top-right quarter) | 680,0,680,360 |
  | 0,0,1280,752 | 0,0,1360,720 | 0,0,426,752 (left third) | 0,0,453,720 |
  | -1920,0,1920,1032 | 2560,0,1920,1032 (same `id`, moved to the right) | -1900,50,800,600 | 2580,50,800,600 |

A maximized entry is maximized on the mapped monitor; a minimized entry stays minimized with its `restore`
rectangle mapped the same way, so it comes up on that monitor later.

The frame is in physical pixels and is put back in physical pixels. A window that lands on a monitor with
another scale gets `WM_DPICHANGED` after the move and may resize itself; the library's re-check after
100 ms puts it back on the rectangle (`design.md` section 4, step 12).

### 6.3 Blank spots and the taskbar

A **blank spot** is an entry with no match whose state is normal or maximized. An unmatched minimized
entry is not one: nothing of it was on the screen.

- **Order of the spots**: left to right, as the taskbar is read: by the left edge of the target rectangle
  (for a maximized entry, of its monitor's work area), then the top edge, then file order.
- **Candidates**: the live ordinary windows that are not a match of this restore and for which
  `IsHungAppWindow` is false, in **taskbar order** (`Taskbar.Order(hwnds)`, section 7): the buttons left to
  right; the windows of one combined button with the most recently used first (stacking order); windows
  that have no button the script can see (taskbar overflow, the taskbar could not be read) last, most
  recently used first. Minimized windows are candidates like any other: a minimized window is the best
  kind of "not already showing".
- **Assignment**: the first spot gets the first candidate, the second spot the second, and so on. A fill
  takes the spot's state: on a normal spot its frame goes on the spot's rectangle; on a maximized spot it
  is maximized on that monitor.
- A candidate that refuses to move (`busy`, `access-denied`) loses the spot to the next candidate, as a
  refused window does in a multi-window layout. The spots are placed left to right, before the matched
  windows, so a spot further right is not placed yet when one to its left loses its fill: the left spot
  takes the right spot's candidate, the right spot the next one, and the last spot may be left empty
  (`SnapSave._Refill`). A spot already placed keeps its window. Maximized spots are placed before the
  normal ones; a normal spot's refusal does not take a maximized spot's window. (Review fix: the build gave
  the left spot the next unreserved candidate, after the one the right spot held.)
- **No candidate left**: the spot stays empty. That is counted and said in the tooltip.
- A fill that cannot take the spot's size (its own minimum is larger, or it cannot be resized) is treated
  as in a snap: it keeps the size it insists on and is anchored by `Snap._Anchor` (left and top edge on
  the spot's, pulled back inside the work area). Status `size-limit` or `fixed-size` in its result.

Dan's "the first window that isn't already showing" is read as: the first that this restore is not
already showing in the arrangement. A visible window that is not part of the arrangement is taken.

### 6.4 Moving the windows

Every matched window and every fill has a target state and rectangle. A window already there (same state;
for normal, `Snap._ReadFrame` equals the target) is not touched. The others move together, in this order:

1. **To minimized** (entry minimized, window not): `SetWindowPlacement` with `showCmd` 7
   (`SW_SHOWMINNOACTIVE`), `rcNormalPosition` = the `restore` rect back in workspace coordinates, `flags` =
   `WPF_ASYNCWINDOWPLACEMENT` (4), plus `WPF_RESTORETOMAXIMIZED` (2) when `maxOnRestore` is 1. A window that
   is already minimized gets the same call, so that its restore rectangle is the saved one.
2. **To maximized**: `SetWindowPlacement` with `showCmd` 3 (`SW_SHOWMAXIMIZED`), `rcNormalPosition` = the
   `restore` rect, flags 4, the transition switched off for the call (`DWMWA_TRANSITIONS_FORCEDISABLED`)
   unless `Snap.Animate`. Windows maximizes a window on the monitor its restore rectangle is on. A window
   that is already maximized on another monitor is first put to normal on the restore rect (`showCmd` 4,
   `SW_SHOWNOACTIVATE`), then maximized. A fill uses the entry's `restore` rect as its own rect; its
   invisible borders may differ from the saved app's by a few pixels, which shows only when the user
   un-maximizes it.
3. **To a normal frame**: all of them through `Snap.Prestage` with rectangle jobs (section 8), which sends
   every window its move without waiting for the app, so the apps lay themselves out side by side; then
   each through `Snap.ToRect(target, hwnd, {square: entry.square, activate: false})`, which finds the
   window on its rectangle or moves it the rest of the way, and makes and checks the result as for any
   snap. A minimized or maximized window that goes to a normal frame is restored onto it in one call,
   without activation and without the restore animation (`design.md` section 4, step 8).

A matched window that does not answer (`IsHungAppWindow`, or no answer to `WM_NULL` within 30 ms) is not
sent anything: a move sent to it would be carried out whenever it answers again. It counts as "could not
be moved" (`busy`). Its entry is not a blank spot: the window exists.

### 6.5 Stacking and focus

- **Stacking.** The windows of the restore that are not minimized now (matches and fills) should stand in
  the entries' order, entry 1 on top, above every other window of the normal band. If the stacking over
  the screen already starts with them in that order, nothing is touched. Otherwise each goes to the top of
  the normal band, the lowest entry first, with `SnapSplit._ToTop` (topmost, then not topmost: the only
  raise that works from a background process, and it gives always-on-top back to owned palettes; `design.md`
  section 19). The window that gets the focus (below) is put first in that order, also when a window was
  raised above it without activation before the save (review fix). A window that is always-on-top now is
  left in its band. Whether a window was always-on-top
  when saved is not restored. A window that does not answer is not raised.
- **Focus.** The live window of entry `active` (its match, or the fill of its spot) is activated at the
  end (`SetForegroundWindow`; `WinActivate` if that fails), unless it is minimized or does not answer. With
  `active` 0, or when that entry has no window, nothing is activated; but if the window that had the focus
  was minimized by this restore, the top window of the restore gets it.
- Windows that are not a match or a fill keep their place, size, state and corners. They may end up behind
  the restored windows.

### 6.6 Result, log, tooltip

`SnapSave.Last` and the return value:

```
{action: "restore", slot, status: "done" | "empty" | "none", ms, taskbar: "read" | "unreadable" | "not-needed",
 taskbarMs, matched, filled, empty, stuck, active: hwnd or 0,
 windows: [ {entry: n, hwnd, how: "hwnd" | "title" | "similar" | "app" | "fill" | "",    ; "" = spot left empty
             state, monitor: "id" | "name+rect" | "rect" | "name" | "primary",
             target: rect, moved: true | false,
             result: the Snap.ToRect result, or {status: "maximized" | "minimized" | "refused", reason}} ]}
```

`status` is `none` when no entry has a window after matching and filling. `ms` runs to the end of the
function. One JSON line per press in `SnapSave.LogFile` (environment variable `SNAP_SAVE_LOG` at `Init`;
`test/vm.sh main` sets it). The tooltip of section 3.

## 7. Reading the taskbar (`scripts/windows/taskbar.ahk`, class `Taskbar`)

Windows 11's taskbar is a XAML island; its buttons are reachable only through UI Automation. Stock
AutoHotkey v2 can call it with `ComObject` and `ComCall`; no library is needed. The probe
`test/taskbar-probe.ahk` does all of the following and is the reference for the slot numbers.

**The buttons.** `CUIAutomation` (`{ff48dba4-60ef-4201-aa87-54103eef594e}`), interface `IUIAutomation`
(`{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}`), created once and kept. `ElementFromHandle` (slot 6) of the
window of class `Shell_TrayWnd`; one `FindAllBuildCache` (slot 8 of the element; `TreeScope_Descendants` =
4) with a property condition `ClassName` (30012) = `Taskbar.TaskListButtonAutomationPeer`
(`CreatePropertyCondition`, slot 23; the VARIANT is passed by pointer) and a cache request
(`CreateCacheRequest`, slot 20; `AddProperty`, slot 3) for `AutomationId` (30011) and `BoundingRectangle`
(30001). One cross-process call returns every button; `CachedAutomationId` is slot 61 and
`CachedBoundingRectangle` slot 75 of each element (`Length` slot 3, `GetElement` slot 4 of the array). The
buttons are sorted by the left edge of their rectangle, then the top edge. On the VM the order returned was
already left to right in every run.

Then the same for every window of class `Shell_SecondaryTrayWnd` (the taskbars of other monitors), those
taskbars taken left to right; a window already listed is not listed again. Not testable on the VM.

**From button to windows.** The `AutomationId` says what the button stands for (measured, section 12):

- `Window: 0x<hex>` (taskbar set to "never combine"): that one window.
- `Appid: <id>` (combined, the default): every window whose app id is `<id>`. A pinned app with no window
  open has a button too; it stands for no window.

**A window's app id** (`Taskbar.AppId(hwnd)`):

1. The shell's own answer: `IApplicationResolver::GetAppIDForWindow`, the interface the taskbar itself
   asks. Object `{660B90C8-73A9-4B58-8CAE-355B7F55341B}` (`CLSID_StartMenuCacheAndAppResolver`), interface
   `{DE25675A-72DE-44B4-9373-05170450C140}`, slot 5: `(HWND, LPWSTR* id, BOOL*, BOOL*, BOOL*)`, the string
   freed with `CoTaskMemFree`. **Undocumented**: the ids are the ones taskbar tools have used since
   Windows 8, and they work on the VM's Windows 11, where the call named the right button for 16 of 16
   windows. The object is kept; on any COM error it is dropped and created once more
   (Explorer may have restarted), and if that fails rule 2 is used until the script restarts.
2. Without it, the documented chain: the window's own `AppUserModelID` (`SHGetPropertyStoreForWindow`,
   `PKEY_AppUserModel_ID`); else the process's, for a packaged app (`GetApplicationUserModelId`); else
   `Microsoft.Windows.Explorer` for a `CabinetWClass` window of `explorer.exe`; else empty.

`SnapSave` stores that string as the entry's `app`. Where both rules give a string it is the same string
(measured for Calculator, Edge, Notepad, Paint and Terminal), so a file saved under one rule still matches
under the other; where rule 2 gives nothing, the exe decides (section 6.1).

Under rule 2, `Taskbar.Order` also finds the button of a window with an empty app id by its exe: a button
id of the form `{known folder GUID}\rest` is expanded (`SHGetKnownFolderPath`) and compared with the
process's full path (`QueryFullProcessImageNameW`). On the VM rule 2 with the path comparison, without the
Explorer special case, found the button of 12 of the 16 windows; it missed the two Explorer windows, VS
Code and Task Manager (their ids are set for the whole process, which only the shell knows). With the
special case it would be 14 of 16 (not run); the other two are "windows with no button" below.

**`Taskbar.Order(hwnds)`** returns `{order: [hwnd...], source: "read" | "unreadable", ms}`: the given windows
sorted by button, the windows of one `Appid:` button in the order given (the caller passes stacking order),
windows with no button after all others in the order given. When the taskbar window is missing, the COM
object cannot be made, or no button is found: `source` is `unreadable` and `order` is the input unchanged
(the most recently used first). That is the case on Windows 10 and with a replacement taskbar.

Within one combined button the taskbar's own order (oldest window first, visible with "never combine") is
not readable, hence "most recently used first" there.

## 8. Additions to the snapping library

Nothing existing changes its behaviour; `test/run-all.sh` must pass as before.

**`Snap.ToRect(rect, win := "A", opts := "")`** (`lib/snap.ahk`) and the helper `SnapToRect(l, t, w, h, win
:= "A")`: put a window's visible frame on a rectangle of physical desktop pixels (`{l, t, r, b}`, as
`Win32.LTRB` makes). It is `ToCell` from step 3 on, with the rectangle in the place of the cell: the same
eligibility rule, responsiveness check, one-call leave from maximized, minimized and arranged, measured
insets, read-back, corrective moves, size-limit and fixed-size handling, the virtualized and shrunk window
rules, the deferred re-check, and the same result object (`cell` = the rectangle, `grid` = `"rect"`).
`ToCell` and `ToRect` share `_Place`; `ToCell` only computes the cell first.

- The monitor is the one the rectangle is on (`MonitorFromRect`, nearest).
- The bounds that stand for the work area in `_Anchor` and `_ApproxHolds`: the monitor's work area, widened
  to include the rectangle when the rectangle is not inside it. So a rectangle that hangs over the screen's
  edge is taken as it is, and only a window that cannot have the rectangle's size is pulled back.
- `opts.square` (default true): true = corners, border and tracking as for any snap (`_Cosmetics`). False =
  the corners and the border are left as they are, the window is not tracked, and a window that was tracked
  is un-snapped (`Snap.Unsnap`): it has left its cell. The fit then also skips what only square corners
  need: a bitmap-stretched window already on the rectangle is not searched for a size without the
  transparent line of `design.md` section 8, so a correct frame is never moved by a pixel for corners that
  stay round (review fix: the build passed `square` to `_Cosmetics` only).
- `opts.activate` (default true): true = a minimized window is brought back active, as `ToCell` does.
  False = `SW_SHOWNOACTIVATE` and no `SetForegroundWindow`; `SnapSave` sets the focus once at the end.

**`Snap.Prestage`** takes jobs `{hwnd, rect}` beside the grid jobs `{hwnd, cols, rows, ...}`: the job's
rectangle is its cell and the rectangle's monitor its monitor.

**`lib/win32.ahk`**: `Win32.Monitors()` (the list of section 5 step 2: `{hmon, name, id, primary, mon,
work, dpi}`, sorted) and `Win32.MonitorOfRect(rect)`.

## 9. Edge cases

| Case | What happens |
| --- | --- |
| Slot empty; no file | nothing moves; tooltip `Arrangement N is empty...` |
| File edited by hand | read again at the next key; lines not understood are skipped (section 4) |
| File cannot be read or written | read: three empty slots, the file is kept as `.bad` at the next save. Write: the arrangement stays in memory, the tooltip names the path |
| No window open at save | not saved; the slot keeps what it had |
| None of the entries has a match | every normal or maximized entry is a blank spot and is filled from the taskbar, left to right; with no window open at all: status `none`, tooltip `none of its windows are open` |
| More blank spots than candidates | the first spots are filled, the rest stay empty |
| An app has fewer windows open than entries | the best matches by tier get the windows; the other entries are blank spots |
| An app has more windows open than entries | the extra windows are not part of the restore (they are fill candidates) |
| Window not responding (matched) | not moved, not raised, counted in `could not be moved`; its entry is not filled. `IsHungAppWindow` and a 30 ms `WM_NULL` probe, so one hung window costs at most 30 ms |
| Window not responding (candidate) | passed over |
| Elevated window, script not elevated | saved like any other (reading works). At restore `SetWindowPos` is denied: a match counts as `could not be moved`, a candidate loses the spot to the next one. `UseUiAccess` in `main.ahk` is the way around. Not testable on the VM (everything runs elevated) |
| Fixed-size window (a dialog-style main window, Character Map) | as a match it only moves (its size is the saved one). As a fill: moved, not resized, anchored (6.3) |
| Fill with a minimum size above the spot | `size-limit`, anchored, never past the work area |
| Entry maximized, window now normal on another monitor | maximized on the entry's monitor (6.4 step 2) |
| Entry normal, window now minimized or maximized | restored onto the frame in one call, not activated |
| Entry minimized | the window is minimized; its restore rectangle is the saved one. Without a match: nothing |
| Window snapped by Windows itself (Win+Left) when saved | its frame is saved and put back; it is no longer "arranged" for Windows afterwards (dragging it away does not bring an older size back) |
| Square corners | only entries with `square=1` get them (and are tracked, so a drag un-snaps them as usual) |
| Monitor gone | proportionally onto the primary monitor's work area (6.2) |
| Resolution, scale, monitor position or taskbar changed | proportionally onto the same monitor's new work area |
| Same monitor, new `\\.\DISPLAYn` number | found by `id`, else by `rect` |
| Windows on another virtual desktop | not saved, not matched, not used as fills |
| UWP apps (`ApplicationFrameHost.exe`) | told apart by `app` (Calculator is not Settings) |
| Always-on-top windows | saved and placed like any other; they stay in their band; always-on-top itself is neither saved nor changed |
| The picker panel open | closed by the key; never saved, matched or used |
| A window open since the save, not in the arrangement | untouched, unless it is taken as a fill |
| The same window in two or three slots | each slot stands alone |
| Script restarted | slots come from the file; tiers 1a and 1c still find windows that stayed open |
| Windows restarted | tiers 1a and 1c find nothing; titles and apps decide |
| Taskbar not readable (Windows 10, a replacement taskbar, Explorer restarting) | fills taken most recently used first; the tooltip says so |
| Taskbar overflow (more buttons than fit) | the windows behind the `...` button have no button in the tree: they come after the visible ones, most recently used first |
| Key held down | one save or restore per press |
| Save pressed by mistake | `<file>.bak` is the file as it was before that save |

## 10. Timing

Target, as for everything else here: under 400 ms from the key-down event to the last window's frame on
its final rectangle, measured from another process (the method of `split-keys.ahk`).

Budget on the VM, from what is known:

| Part | Time | Source |
| --- | --- | --- |
| live windows, their app ids, monitors | about 5 to 10 ms for 16 windows | section 12 (windows 3.4 to 4.9 ms, app ids 1.7 to 6.8 ms, monitors 0.7 ms) |
| matching | under 1 ms | arithmetic on a few dozen strings |
| taskbar read, only when there is a blank spot | 36 to 72 ms, 104 ms the first time in a process | section 12 |
| moving the windows together | 13 to 207 ms for up to six windows | `design.md` section 19, *Measured* |

So about 250 ms in the worst measured combination, with room to 400. If the build finds the first
taskbar read too slow, `Taskbar` may create its COM objects at `Init` (7.7 ms measured); it must not read
the taskbar on a timer.

A save does not move anything; target under 100 ms to the file written.

## 11. Files and API

```
main.ahk                  + #Include scripts\windows\snap-save.ahk (after snap-split.ahk)
hotkeys.ahk               + the section of section 3
.gitignore                + /saved-arrangements.ini, /saved-arrangements.ini.bak, .tmp, .bad
lib/
  win32.ahk               + Win32.Monitors(), Win32.MonitorOfRect(rect)
  snap.ahk                + Snap.ToRect, SnapToRect, rectangle jobs in Snap.Prestage (section 8)
scripts/windows/
  browser-pages.ahk       page capture, protected storage and browser launches
  taskbar.ahk             new: class Taskbar (section 7). #Include win32.ahk. No snapping in it
  snap-save.ahk           new: class SnapSave. #Include snap-split.ahk and taskbar.ahk
test/
  taskbar-probe.ahk       the design-stage probe (exists)
  browser-pages.ahk       closed-browser restore and repeated restore
  save-test.ahk           in-process tests: model, file, torect, taskbar (section 13)
  save-keys.ahk           the real hotkeys at a running main.ahk, from another process (section 13)
  vm.sh                   `main` also sets SNAP_SAVE_LOG and SNAP_SAVE_FILE
  run-all.sh              + the scenarios of section 13 at D1 and D4
docs/
  layouts-save-design.md  this file
  screenshots/            the README's pictures (section 14)
README.md, test/README.md + their sections
```

```ahk
class SnapSave {
    static File := ""                 ; "" at Init = env SNAP_SAVE_FILE, else A_ScriptDir "\saved-arrangements.ini"
    static Slots := 3
    static Notify := true             ; the tooltip after a save or restore
    static LogFile := ""              ; JSON lines; "" at Init = env SNAP_SAVE_LOG
    static Last := ""                 ; the most recent result (sections 5 and 6.6)

    static Init()
    static Save(slot)                 ; section 5
    static Restore(slot)              ; section 6
    static Slot(n)                    ; the arrangement in memory: {saved, active, monitors: [...], windows: [...]} or ""
    static Match(entries, live)       ; pure, section 6.1
    static Similarity(a, b)           ; pure
    static MapMonitor(saved, live)    ; pure, section 6.2
    static MapRect(r, a, b)           ; pure
    static Parse(text), static Format(slots)   ; pure: file text <-> slots
}
SnapSaveSlot(n) => SnapSave.Save(n)
SnapRestoreSlot(n) => SnapSave.Restore(n)
SnapSaveBind(modifier, table)         ; rows [key, "save" | "restore", slot]
```

Notes for the builder, each one met while probing: AutoHotkey names are case-insensitive, and a variable
may not share a name with a function (`LOG` against `Log()`, `got` against `Got()` both stopped the probe).
A raw interface pointer from `ComCall(..., "ptr*", &p)` must be released with `ObjRelease`; a BSTR out
value freed with `SysFreeString`. `SnapSplit._ToTop` and `SnapSplit.Held` are used as they are, not copied.

## 12. What the design stage measured

On the VM, 2026-11-18: Windows 11 Pro, one monitor 1280x800 at 100%, AutoHotkey 2.0.30, everything
elevated. Sixteen ordinary windows of thirteen apps open (Font Viewer, Registry Editor, Character Map,
three Notepad, two Explorer, a console, Terminal, Edge, VS Code, Calculator, Paint, Task Manager, an
AutoHotkey Gui); Explorer, Edge and Store pinned. `test/vm.sh run taskbar-probe.ahk`.

**The taskbar through UI Automation, from plain AHK v2.** It works with `ComObject` and `ComCall` alone.

- 15 buttons for the 13 running apps and the 2 pinned ones without a window, all of class
  `Taskbar.TaskListButtonAutomationPeer`, returned left to right (checked against their rectangles, four
  runs).
- Ids: `Appid: Microsoft.Windows.Explorer`, `Appid: MSEdge.edgeprofile.Default`,
  `Appid: Microsoft.WindowsNotepad_8wekyb3d8bbwe!App`, `Appid: {1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\cmd.exe`
  (an exe behind a known-folder GUID), `Appid: Microsoft.VisualStudioCode.Portable`,
  `Appid: Microsoft.AutoGenerated.{923DD477-5846-686B-A659-0FCCD73851A8}` (Task Manager). Names: `Notepad -
  3 running windows`, `Microsoft Edge pinned`: localized text, not used.
- Time for the buttons: 103.8, 66.0, 71.0 and 86.6 ms for the first read in a new process (four
  processes); 20 reads in one process 36.3 to 72.3 ms, median 44.4. Creating the object: 7.7 ms. Reading
  the whole tree under the taskbar instead of the buttons alone: 48 to 56 ms.
- **Button to windows.** `IApplicationResolver::GetAppIDForWindow` gave, for each of the 16 windows, exactly
  the id of its button: 16 of 16. 5.6 to 6.8 ms for the 16 the first time, 1.7 to 4.3 ms again. The
  documented chain of section 7 rule 2 with the path comparison, without the Explorer special case: 12 of
  16 (missed: two Explorer windows, VS Code, Task Manager).
- **"Never combine"** (`TaskbarGlomLevel` 2, set for the probe and removed again): one button per window,
  id `Window: 0x103ca`, the windows of one app oldest first. Eleven buttons fit; the other windows sat
  behind the `...` overflow button and were not in the tree. The last visible button was Task Manager's
  (the active window at that moment), with an `Appid:` id, not a `Window:` one.

**The hotkeys.** Ctrl+Win+Alt+F1, F2, F3, F5, F6, F7, sent as separate key events at `SendLevel 1` from
another script. With a script binding them: all six fired, each once. With no script: the foreground
window, the list of windows and the screen were the same 1.5 s after each (Task Manager active).

**A second monitor.** Not cheaply possible. The VM has one display adapter with one output (`Red Hat VirtIO
GPU DOD controller`, `\\.\DISPLAY1`, one monitor `DISPLAY#RHT1234#...`). A second output needs another
display device on the QEMU command line of the shared VM (`compose.yaml` of the windows-vm repo, not this
project's to change) or a virtual display driver installed in the guest, and `winvm screenshot` shows one
head. So the monitor rules are tested with made-up monitor lists (L3) and by changing the one monitor's
resolution and scale (L23), and the README says that two real monitors were not tested. Reading the
monitor list with names and hardware ids: 0.7 ms.

Not probed, left to the build: `Snap.ToRect`, the placement calls of 6.4, the stacking and focus of 6.5.
They are the calls `lib/snap.ahk` and `lib/snap-split.ahk` already make.

## 13. Test plan

Everything on the VM through `test/vm.sh`. `save-test.ahk` includes `scripts\windows\snap-save.ahk` and calls it in
process. `save-keys.ahk` is a separate process: it presses the real keys at a running `main.ahk`
(`test/vm.sh main`), reads windows with its own code and reads `main.ahk`'s log and file. Both print JSON
lines and exit 1 when a criterion fails.

### How things are measured

- **Frame**: `DwmGetWindowAttribute(hwnd, 9)` read by the harness, against the frame the harness itself
  read before the save. Error per side in pixels; pass is `0/0/0/0`.
- **State**: `IsIconic`, `IsZoomed`; for a maximized or minimized window also `rcNormalPosition` against
  the one read before the save.
- **Stacking**: the order of the arrangement's windows in a `GetTopWindow` walk.
- **Untouched**: frame, state and stacking position among themselves of every window that is not part of
  the restore, before and after.
- **Time**: from the key-down event to the last change of any window's frame, polled from the harness
  process (as `split-keys.ahk`). 400 ms or more fails.
- **The file**: parsed by the harness's own reader (not `SnapSave.Parse`).
- **The tooltip**: the text of `main.ahk`'s `tooltips_class32` window.
- **Screenshot evidence**: a screenshot at save time and one after the restore, and the number of pixels
  that differ outside the taskbar. Reported, not a pass criterion (carets blink, the tooltip is up).

`scramble` below means: every window of the arrangement moved to another place and size, one maximized,
one minimized, the stacking reversed, another window activated.

### Scenarios

| # | What | Trigger | Pass criterion |
| --- | --- | --- | --- |
| L1 | Title similarity, no windows | `save-test.ahk model` | the five values of the table in 6.1, to three decimals; `Similarity(a, a)` = 1; symmetric |
| L2 | Matching, no windows: a table of entries and live records covering each tier, two entries with the same title, the two-project VS Code case of 6.1, Calculator against Settings (same exe, other `app`), an entry whose `hwnd` now belongs to another exe, more entries than windows, more windows than entries | `save-test.ahk model` | the expected live window and tier for every entry; no live window used twice |
| L3 | Monitors, with made-up lists: unchanged pair; second monitor gone; resolution changed; same `id` under another name; same `id` at another position; a monitor left of the primary (negative coordinates); `id` empty on both sides | `save-test.ahk model` | `MapMonitor`'s monitor and `how` as expected; `MapRect` gives the six rows of the table in 6.2 exactly; with equal work areas the rectangle is returned unchanged, also one hanging past the edge |
| L4 | The file: three arrangements written, read back; titles with U+200B, `é`, `日本`, `=`, `;`, `[x]`, a trailing space; then hand edits: a changed `frame`, an unknown key, a window section without `exe`, a truncated last line, no `version`; no file | `save-test.ahk file` | read back equal to what was written; the edited frame is used; unknown key ignored; the broken section dropped and the rest kept; no `version`: three empty slots; no file: three empty slots; the written file is valid UTF-8 without BOM |
| L5 | `Snap.ToRect` on notepad, explorer, edge, terminal, vscode, regedit, conhost, calc: six rectangles each (odd sizes, touching two work-area edges, 100 px past the right edge of the screen); from maximized, from minimized with `activate: false`, from Win+Left; charmap (fixed size); edge on a 300 x 200 rectangle; `square: false` on a window snapped before | `save-test.ahk torect`, D1 and D4 | frame error `0/0/0/0`, status `exact`, under 400 ms; after minimized the foreground window is unchanged; charmap `fixed-size`, size unchanged, left and top on the rectangle; edge `size-limit`, left and top on the rectangle, inside the work area; with `square: false` attribute 33 reads its pre-snap value and `Snap.Tracked` no longer has the window |
| L6 | Nothing existing changed | `test/run-all.sh` | passes as on `main` |
| L7 | Taskbar order against Windows itself: seven apps opened in a known order (none pinned), `main.ahk` stopped; then, for each of the first ten buttons that has exactly one window, the harness presses Win+digit, which activates that button's window (never for a pinned button without a window: that would start the app) | `save-test.ahk taskbar` | the window Win+digit activates is the one `Taskbar.Order` has for that button; the seven apps come in the order they were opened; `source` is `read`; the read takes under 150 ms. The same with the app resolver switched off (rule 2 of section 7): the same order for the apps rule 2 can name |
| L8 | Save through the key: six windows on known frames (two snapped side by side, four floating on odd rectangles, one of them partly past the right edge), a seventh maximized, an eighth minimized; a known stacking order and active window | `save-keys.ahk save` | no window moved or changed state; the file's slot 1 has the eight entries in the harness's stacking order, each `frame` or `restore` equal to what the harness read, `state`, `exe`, `title`, `class` right, `active` right, the monitor record equal to the harness's reading; tooltip `Arrangement 1 saved: 8 windows`; under 100 ms from key to file |
| L9 | Restore in the same session: L8, then scramble, two more windows opened (not in the arrangement), then F1 | `save-keys.ahk restore` | every entry's window: frame error `0/0/0/0`, state as saved, `rcNormalPosition` of the maximized and the minimized one as saved; stacking among them as saved and above the two others; the saved active window is the foreground window; the two others untouched; log: every `how` is `hwnd`, `taskbar` is `not-needed`; tooltip `Arrangement 1: all 8 windows back in place`; under 400 ms |
| L9c | Control: the frames of L9 checked against another slot's saved frames | `save-keys.ahk restore` | the check must fail. If it passes, the frame check is broken |
| L10 | Restore by title: as L9, but before F1 the harness removes every `hwnd=` line from the file. (a) titles unchanged; (b) two Gui windows of one exe whose titles were changed since the save (`report - draft 2` saved, `report - draft 3` now; `notes - today` saved, `notes - monday` now), saved in the order that a first-come match would get wrong; (c) one of them with a title that shares no word | `save-keys.ahk titles` | (a) every `how` is `title`; (b) `similar`, each window on the frame of its own entry; (c) `app`; frames `0/0/0/0` |
| L11 | Closed apps are filled from the taskbar: arrangement of five windows saved; two of them closed; four other windows open (not in it), whose taskbar order the harness knows from the order it opened them, the first one minimized; F1 | `save-keys.ahk fill` | the left blank spot holds the first of the four in taskbar order, the other spot the second, each with frame error `0/0/0/0` against the spot's frame (kinds that fit are chosen); the minimized one was restored without taking the focus from the saved active window; the third and fourth untouched; log `taskbar: "read"`; tooltip `Arrangement 1: 3 of 5 windows back in place` and `2 empty spots filled from the taskbar`; under 400 ms |
| L12 | More blank spots than candidates: as L11 with one other window only | `save-keys.ahk fill` | one spot filled, one empty; tooltip has `1 spot left empty`; nothing else moved |
| L13 | Nothing to bring back: arrangement saved, every window closed, F1 | `save-keys.ahk none` | status `none`, tooltip `Arrangement 1: none of its windows are open`, no error dialog |
| L14 | Empty slot: F3 with slot 3 never saved | `save-keys.ahk empty` | no window's frame or state changes; tooltip `Arrangement 3 is empty. Ctrl+Win+Alt+F7 saves one` |
| L15 | Three slots: the same six windows saved in three different arrangements with F5, F6, F7, then F2, F3, F1 | `save-keys.ahk slots` | after each key every frame is that slot's, `0/0/0/0` |
| L16 | Across restarts: (a) save, stop and start `main.ahk`, scramble, F1; (b) save, close every window, open the same apps again, F1 | `save-keys.ahk restart` | (a) as L9, `how` `hwnd`; (b) frames `0/0/0/0`, `how` `title` or `similar` or `app`, none `hwnd` |
| L17 | States: entry maximized and the window now normal; entry minimized and the window now normal; entry normal and the window now maximized; and now minimized | `save-keys.ahk states` | `IsZoomed` / `IsIconic` as saved; the harness then un-maximizes and restores the first two: their rect equals the saved `restore`; the last two: frame `0/0/0/0`, not activated |
| L18 | A window that does not answer (`stall.ahk`): (a) it is a match; (b) it is the first fill candidate | `save-keys.ahk hung` | (a) it is not moved, also not after it answers again; every other window as L9; tooltip has `1 window could not be moved`; under 400 ms. (b) the spot goes to the next candidate |
| L19 | Fills that cannot take the spot: a 300 x 200 spot with Edge first in taskbar order; then with Character Map first | `save-keys.ahk limits` | `size-limit` / `fixed-size` in the log; left and top edge on the spot's; the frame inside the work area |
| L20 | Held key: three auto-repeat key-downs of F1 | `save-keys.ahk held` | one restore in the log (synthetic keys, as for the layouts) |
| L21 | The picker open, then F1; and then F5 | `save-keys.ahk picker` | the panel closes; the arrangement is restored; the saved file has no entry for the panel |
| L22 | Timing set: eight windows (vscode, terminal, edge, explorer, notepad, regedit, conhost, calc); 20 presses of F1 after a scramble; 10 after maximizing all eight; 10 with two of them closed and two fills | `save-keys.ahk timing`, D1 and D4 | every press under 400 ms; median and worst printed |
| L23 | The display changes between save and restore: saved at D1 (notepad, explorer, edge, terminal, vscode: two halves and three floating), the display set to D2 (1360x768), F1; back to D1, F1 | `run-all.sh` | at D2 every frame equals the harness's own proportional mapping (written out again in the harness) exactly, except a window held by its own minimum size, which must be anchored as 6.3 says; shared edges still shared, nothing past the work area; back at D1 `0/0/0/0` against the saved frames |
| L24 | The backup: F5 twice with different arrangements | `save-keys.ahk backup` | `<file>.bak` is byte for byte the file after the first save; the second tooltip has the `Replaced the one from` line |
| L25 | The README's screenshots, over the real wallpaper | `save-keys.ahk shots` | the four files of section 14 exist; looked at by the builder and the verifier |

Manual, on Dan's PC (two or more monitors), not run by anyone on the VM:

| # | What | Pass |
| --- | --- | --- |
| M1 | Windows on both monitors, one maximized on the second; save; move everything to the first monitor; restore | every window on its monitor and frame; the maximized one maximized on the second |
| M2 | Save with two monitors; unplug the second; restore; plug it in again; restore | first: its windows proportionally on the primary, inside the work area; second: back on the second monitor, exactly |
| M3 | Close two apps of an arrangement, restore, with the taskbar on its usual settings | the spots hold the leftmost taskbar windows that were not part of it |

### Not covered

Two real monitors and mixed scales (M1 to M3 are manual); secondary taskbars; a non-elevated script with
elevated windows; Windows 10 and replacement taskbars (the `unreadable` path is tested by making
`Taskbar.Order` fail, not on such a system); taskbar overflow; an auto-hide taskbar; full-screen apps;
Chrome, Firefox, Office; a real keyboard.

## 14. The README section

A new section after "Layouts: several windows at once", in the README's style: **"Saved arrangements: put
every window back"**. Content:

1. Two sentences: what a save records and what the restore key does.
2. The hotkey table of section 3.
3. The rules, as short bullets: what is saved; how a window is found again (the four tiers in plain
   words); same monitor, and what happens when it is gone or changed; states, stacking, focus; the blank
   spot rule with the taskbar, left to right; what is not touched; the file (where, readable, the `.bak`);
   the tooltips.
4. The pictures, taken on the VM at 1280x800 over the real wallpaper (no backdrop), each with one line of
   caption:

   | File | Shows |
   | --- | --- |
   | `docs/screenshots/arrangement-1-saved.png` | six apps arranged (two snapped halves' worth of tiling plus floating windows), the `Arrangement 1 saved: 6 windows` tooltip up |
   | `docs/screenshots/arrangement-2-scrambled.png` | the same windows moved, resized, one maximized |
   | `docs/screenshots/arrangement-3-restored.png` | after Ctrl+Win+Alt+F1: as the first picture, the `all 6 windows back in place` tooltip up |
   | `docs/screenshots/arrangement-4-filled.png` | two of the apps closed, then F1: their spots hold the leftmost other taskbar windows; the tooltip says `2 empty spots filled from the taskbar`; the taskbar is in the picture |

   PNG, 1280x800, under 400 KB each (reduce the palette with Pillow if larger). No notification toast in
   them: on 2026-11-18 a OneDrive "Turn On Windows Backup" toast came up on the VM during the probes.
5. Measured times, as the other sections give them.
6. In "Tests": the two new scripts. In "Not covered": the list of section 13, and plainly: **tested with
   one monitor; the monitor rules were tested with made-up monitor lists and by changing the resolution,
   not with two real monitors.**
7. In "Use it from your own script": `SnapToRect(l, t, w, h)`, `SnapSaveSlot(n)`, `SnapRestoreSlot(n)`.

## 15. Not in this version

- Starting apps that are closed. A closed app's spot is filled, as Dan asked.
- More than three slots, or named slots. `SnapSave.Slots` and the key table are the only two places that
  say three.
- Tabs, documents or scroll positions inside a window.
- Virtual desktops: only the current one is saved and restored.
- Restoring always-on-top.
- Restoring by itself when a monitor is plugged in.
- A panel that shows the slots.

## 16. Choices that are Dan's taste

Each is one line to change.

- **The keys**: F1 F2 F3 back, F5 F6 F7 save. On a laptop whose F row needs Fn, digits or letters may suit
  better; Ctrl+Win+Alt with 0, Q, W, R, A, S, Z, X, P and the punctuation keys is still free.
- **The word** "arrangement".
- **A save replaces the slot at once**, with no question. The `.bak` file is the undo.
- **Fills**: any ordinary window that is not part of the arrangement, visible or minimized; within one
  taskbar button the most recently used first; the leftmost blank spot first.
- **Unrelated windows stay where they are**, also when they now lie behind the restored ones. They are not
  minimized.
- **Square corners** only for windows that had them when saved.

## 17. What the build changed and measured

Built 2026-11-18 on the VM of section 12 (Windows 11 Pro, one monitor 1280x800 at 100%, AutoHotkey 2.0.30,
everything elevated). Another thread was running a dev server, an Electron app and builds on the shared VM
at the same time, so the times below are on a loaded machine.

### Changes against the sections above

- **Focus (6.5).** `SetForegroundWindow` from `main.ahk` failed after every restore (the hotkey came from a
  synthetic key event; the script is in the background). `WinActivate` then worked but took 83 ms, most of
  it `A_WinDelay`. The restore now calls `SetForegroundWindow` with its input attached to the foreground
  window's thread and the target's thread (`AttachThreadInput`), and only if that fails `WinActivate` with
  `SetWinDelay(-1)` for the hotkey's thread. Not when the foreground window is hung (attaching to a hung
  thread can block). With Windows Terminal in front before the press the attached call worked every time
  (26 ms); with Paint in front it failed every time and `WinActivate` took 85 to 130 ms (its fallbacks;
  `SwitchToThisWindow` was tried in between and did not help). The log line says which way it went
  (`focus`: `attached`, `activated`, `failed`, `had`, `none`). The fix round dropped the plain call that came
  first: when Windows refuses it, it flashes the window's taskbar button, and the button stayed red ("wants
  attention") after the attached call had activated the window (README picture 4). The attached call is
  now the first try.
- **`ToRect` with `activate: false` (8).** Windows activated windows brought back from minimized with
  `SW_SHOWNOACTIVATE` in some runs (every one of eight apps in two runs of `save-test.ahk torect`, at D1 and
  at D4) and in none of others, with nothing different in the calls. `_Place` now notes the foreground
  window before it leaves minimized and, when the window it brought back took the foreground anyway, gives
  it back (`SetForegroundWindow`). After that, two runs in a row passed. `ToCell` is unchanged (it activates
  on purpose).
- **Focus before stacking (6.5).** With the stacking first and the focus last, one round trip in eight left
  Paint (the window in front before the press, not part of the arrangement) second from the top, above
  seven restored windows. The focus is now set first, then the restored windows are raised in their order,
  and the stacking is checked again and raised once more if it is still not right (`raised` in the log:
  how many raising passes ran).
- **Fixed-size windows (6.4, section 9).** A matched window without a sizing border (Character Map) whose
  frame size differs from the saved one is given its saved size first (`SetWindowPos`, no move); `ToRect`
  then only moves it. Seen in the screenshots: a scramble had resized Character Map (`SetWindowPos` can), and
  without this the restore left it wider. Fills are not resized this way: they keep the size they insist on
  and are anchored, as specified.
- **Tooltips (3).** During a restore `Snap.Notify` is switched off, so that a per-window message of `ToRect`
  (whose hide timer would cut the summary short at 1.5 s) never appears; the one summary tooltip stays
  2.5 s (`SnapSave.TipMs`).
- **The file (4).** A file that disappeared since it was last read counts as changed: the three slots are
  empty (a deleted file is not resurrected from memory). After a failed write the memory is kept and the
  file is not read again until a write succeeds.
- **The taskbar (7, 10).** `Taskbar.Init` creates the UI Automation object, the condition, the cache
  request and the app resolver when `main.ahk` starts; nothing reads the taskbar before a restore needs it.
- **The log (6.6)** has two more fields: `stages` (ms since the start of the restore at each step: `windows`,
  `matched`, `filled` when the taskbar was read, `prestaged`, `placed`, `waited`, `stacked`, `focus`) and
  `focus`. `moved` is true for a window that `Snap.Prestage` moved too, not only for one `ToRect` moved.
- **Tier 1b among several (6.1)**: the first live window in stacking order with the same title wins, unless a
  later one also has the same class and the first does not.

### Measured

Through the real keys (`save-keys.ahk`), time = key-down event to the last change of any watched window's
frame or state, read from another process:

| Case | Key to last window | In the script (to the focus set) |
| --- | --- | --- |
| Save, 8 windows (L8) | 17 to 34 ms to the file written | 8 to 30 ms |
| Restore, 8 windows: two halves, four floating, one to maximize, one to minimize, one back from minimized, one from maximized (L9) | 191 to 270 ms | 289 to 316 ms with the focus set through attached input, 312 to 471 ms when `WinActivate` had to (Paint in front before the press) |
| The same at D4 (1920x1080, 150%) | worst 285 ms (median of all restores of the run 140 ms) | not collected |
| Restore, 6 floating windows (L15, L16a) | 127 to 129 ms | 150 to 209 ms |
| Restore by title, 9 windows, most already in place (L10) | 29 ms | 90 ms |
| Restore with two spots filled from the taskbar (L11) | 174 to 182 ms (taskbar read 134 to 140 ms, the first in that `main.ahk`) | 200 to 239 ms |
| Restore with one spot filled, one empty (L12) | 79 to 129 ms (taskbar read 37 to 41 ms) | 111 to 145 ms |
| Restore with a window that does not answer (L18a, 10 windows) | 78 to 131 ms | 151 to 195 ms |
| Restore with the picker panel open (L21, 9 windows, most in place) | 51 ms | 106 ms |

Where the time goes in the slowest round trip (`stages`, ms): windows and app ids 5, matching 6, the
asynchronous moves of `Snap.Prestage` done at 85 to 113, every `ToRect` done at 208 to 267 (Notepad back from
minimized: 50 to 100 ms in one `ToRect`, because `Prestage` leaves minimized windows to `ToRect`), stacking
38 to 58 ms, focus 26 ms (85 to 130 ms through `WinActivate`). The frames are all in place before the focus
and the stacking, which is what the 400 ms criterion measures (worst 270 ms at D1, 285 ms at D4); the whole
press including focus and stacking took up to 471 ms in the worst case (one run, with its frames done at 314
ms in the script).

`Snap.ToRect` alone (`save-test.ahk torect`, eight apps, six rectangles each, from maximized, from
minimized without activation): every frame exact or anchored as `size-limit` (Calculator's 502 px minimum
height), worst 123 ms, the foreground window kept every time.

The taskbar read (`save-test.ahk taskbar`): 10 buttons (Explorer, Edge and Store pinned) read in 93 ms the
first time in a new process (1551 ms once, the first read after the VM had just booted with Defender
scanning), `Taskbar.Order` of 8 windows 44 to 108 ms with the app resolver, 44 ms without; both gave the
buttons' order, the two runs differed only in the order of the last two windows (VS Code, Calculator),
whose ids only the resolver knows.

### Test plan: what ran

`save-test.ahk model,file` (L1 to L4), `torect` (L5 without charmap, the 300 x 200 Edge case and the
D4 run), `taskbar` (L7 without the Win+digit comparison); `save-keys.ahk` `empty` (L14), `roundtrip` (L8,
L9, L9c, with the square corners of the two snapped halves), `slots` (L15, L20), `restart` (L16a), `titles`
(L10 b and c; a by the unchanged windows of the same run), `fill` (L11, L12), `hung` (L18a), `picker` (L21),
`none` (L13), `shots` (L25).
L17 is covered inside L9 (entries maximized and minimized from windows that were normal; entries normal from
windows that were maximized and minimized). L24's `Replaced the one from` line is checked in L15; the
`.bak` file's bytes are not.

Not run: L16b (every window closed and opened again), L18b (a fill candidate that does not answer), L19
(fills that cannot take the spot), L22 (20 presses in a row), L23 (the display changed between save and
restore), L7's Win+digit cross-check, and the three manual checks M1 to M3 on a PC with two monitors. **Two
real monitors were not tested.**

D4 (1920x1080 at 150%), the display set by hand and put back to 1280x800 at 100% afterwards: `save-keys.ahk
all` passed (worst 285 ms, median 140 ms); `save-test.ahk torect` failed only its eight "not activated"
checks, before the `ToRect` fix above, and was not run again at D4 after it.

`test/run-all.sh D1` with all of this in it: every saved-arrangement step passed (`save-test.ahk`
model, file, taskbar, torect; `save-keys.ahk all`, worst 199 ms, median 120 ms), and so did `split-keys`,
`snap-keys`, `keytip`, the picker's pixel, model, gone and gdi tests and scenarios 21 and 21b. Three
timing checks of the older tests failed: scenario 10 (one snap call 756 ms), scenario 14 (Notepad and Edge
leaving maximized and minimized: pixels on the cell after 434 to 816 ms) and the picker's P17 (worst opening
102 ms). The VM was loaded by another thread's builds at the time (Defender at 4000+ CPU seconds, memory
compression). An A/B run of scenarios 10 and 14 straight after, alternating this branch's `lib\snap.ahk` and
`lib\win32.ahk` with `main`'s (two rounds each): scenario 10 passed once with this branch and failed three
times, once with this branch and twice with `main`, each time with the same 56 gap pixels in its step 1;
scenario 14 failed once with this branch (pixels never on the cell within its watch) and passed three times,
once with this branch and twice with `main`. `Snap.ToCell`'s path is unchanged apart from one `IsObject`
test, and `main`'s library fails the same way on the same machine, so these are the loaded VM, not the
change; a clean D1 run of the older tests on an idle VM was not obtained on this day.


## 18. Review fix round

A code review and a review of the README's pictures; each code finding was checked against the code first.

| Finding | Change |
| --- | --- |
| `square: false` reached `_Cosmetics` only; `_Fit` still searched a bitmap-stretched window's size for square corners and could move an exact frame by a pixel | `_Place` puts `square` into the context; the line check in `_Fit` and `_VirtualSearch` apply only when it is true (section 8) |
| The same window (by handle) came before the exact title: two Explorer windows that swapped folders went back by handle | tiers 1a, 1b, 1c of 6.1: the title first, the window's own handle preferred among equal titles, the handle alone after |
| The name and rectangle rules of `MapMonitor` took a monitor whose known hardware id differs from the saved one | such a monitor is passed over (6.2) |
| A minimized window's restore rectangle (workspace coordinates) was looked up as desktop coordinates to find its monitor | the monitor is found again with the guessed monitor's work-area offset (section 5, `_Entry`) |
| The restacking could put a window above the one that gets the focus | the focused window goes first in the stacking order (6.5) |
| A refused fill handed its spot to the next unreserved candidate, after the one a spot to its right held | `_Refill`, spots placed left to right (6.3) |
| `save-test.ahk taskbar` never checked the order | four windows with app ids of their own in a known button order; the order is checked with and without the resolver, in two input orders; `_Refill` checked as a model |

Pictures: Notepad (a blank tab) instead of Edge, whose test profile had a second taskbar button; the windows
spread so that each can be told apart, with some wallpaper showing; activated by clicks; the pointer out of
the picture; no OneDrive reminder. A refused `SetForegroundWindow` leaves the taskbar button red after the
window is activated by another call: the restore now tries the attached call first (17, *Focus*), and the
harness avoids `WinActivate` for the pictures. Calculator, opened in the background by `apps.ahk`, still
started with a red button now and then; the pictures were taken in a run where it had none.

Measured after the fix round, D1, idle VM: `test/run-all.sh D1` passed every step except one check of
`picker-keys.ahk` (P8, a hover read on the neighbouring cell after 948 ms; the frame was exact), which passed
when the step was run again; `save-keys.ahk all` worst 202.5 ms, median 126.7 ms over 10 restores;
`save-test.ahk` 63 and 64 checks, no failure. Not run again: D4.
