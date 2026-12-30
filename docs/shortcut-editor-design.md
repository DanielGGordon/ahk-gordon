# Shortcut editor: design

Written 2026-11-18 for stock AutoHotkey v2.0 (v2.0.30 on the test VM), on top of the snapping library
([`design.md`](design.md)), the layout picker ([`picker-design.md`](picker-design.md)) and the saved
arrangements ([`layouts-save-design.md`](layouts-save-design.md)). This is the build specification of a
window that lists every shortcut of this repo, changes them by pressing the new keys, writes them into
`hotkeys.ahk` and restarts the script.

**Status: built** (`lib/shortcut.ahk`, `scripts/shortcuts/shortcut-editor.ahk`), tested on the VM with `test/editor-keys.ahk`
(the real window through `main.ahk`) and `test/editor-test.ahk` (reader, writer, findings in process).
Section 16 says where the build differs from this specification and what it measured. Three hard points
were measured on the VM before the build (section 12): recording a whole chord without Windows or the script
acting on it, checking a rewritten `hotkeys.ahk` before the restart and what a restart does with a broken
file, and whether the opening key is free.

In short:

- **Ctrl+Win+Alt+S**, or **Edit shortcuts...** in the tray menu, opens a window with one list: the shared
  modifier, then every shortcut of `hotkeys.ahk`, grouped by feature. 43 rows today.
- Click a row or press Enter on it, then press the new shortcut. The whole chord is recorded as pressed,
  Win included. While it is recorded no hotkey of this script and no shortcut of Windows reacts.
- The window says at once when the new shortcut is taken: by another row, by Windows, by the Office key,
  or when it has no Ctrl, Win or Alt at all.
- Nothing is written until **Apply**. Apply changes only the key strings of the changed lines of
  `hotkeys.ahk`, keeps the old file as `hotkeys.ahk.bak`, has AutoHotkey check the new file, and restarts
  the script. If the check or the restart fails, the old file is put back and the window says so.
- A line of `hotkeys.ahk` that is written in a form the editor does not know is shown read-only. The
  editor never guesses.
- Same look as the layout picker: its palette, light or dark with Windows, drawn in physical pixels.

## 1. What Dan asked for

His words, 2026-11-18:

> would it be possible to make some kind of graphical/interactive AHK interface for changing shortcuts?
> Like it could have a list of all my shortcuts from my active AHK scripts - and their respective
> shortcuts. I can click something, change the shortcut - and it can update my AHK script AND relaunch it.

Then: "Let's leave it to be scripts only in this repo right now."

So: only what `hotkeys.ahk` binds. Not other scripts, not other programs' shortcuts.

## 2. Words

- **chord**: one shortcut as pressed: zero or more of Ctrl, Win, Alt, Shift, plus one other key.
- **shared modifier**: `SnapModifier` in `hotkeys.ahk`, `^#!` today. Every key written without modifiers of
  its own is pressed with it.
- **key string**: the quoted text in `hotkeys.ahk` that the editor may change: `"Left"`, `"^#!"`.
- **plain key**: a key string with no modifier in it (`"Left"`). Bound under the shared modifier.
- **own chord**: a key string that carries its own modifiers (`"^!q"`, `"$F13"`). The shared modifier is
  not added. New in this design (section 4.2).
- **row**: one line of the list: one shortcut, or the shared modifier.
- **file key**: a row's key string as it is in the file. **Pending key**: as it will be after Apply.
- **finding**: something the editor has to say about a row's chord. A **block** stops Apply. A
  **warning** does not.
- **capture**: the state in which the editor has the whole keyboard and records a chord.
- **card**: the box drawn over the list during a capture or a question.
- **DIP**, `S(d)`: as in `picker-design.md`. `S(d) := Round(d * dpi / 96)`, at least 1.

## 3. What the user sees

One window, 560 x 559 DIP inside its frame, with an ordinary title bar (title `Edit shortcuts`, a close
button, no minimize or maximize button). It can be moved. It has a taskbar button and is in Alt+Tab. It
is not always on top. The title bar has the colour of the panel, so frame and content read as one piece
(section 12, measurement C).

### 3.1 The list

```
+- Edit shortcuts ------------------------------------------------------ x -+
|                                                                           |
|  Click a shortcut, then press the new keys. Nothing is saved until Apply. |
|  +---------------------------------------------------------------------+  |
|  | Shared modifier                                                     |  |
|  |   Modifier, held with every key    Ctrl+Win+Alt                     |  |
|  | Snapping                                                            |  |
|  |   Left half                        Ctrl+Win+Alt+Left                |  |
|  | # Right half                       Ctrl+Win+Alt+Q           changed | ^|
|  |   Top half                         Ctrl+Win+Alt+Up                  | #|
|  |   Bottom half                      Ctrl+Win+Alt+Down                | #|
|  |   Top-left quarter                 Ctrl+Win+Alt+U         duplicate |  |
|  | # Top-right quarter                Ctrl+Win+Alt+U         duplicate |  |
|  |   Bottom-left quarter              Ctrl+Win+Alt+J                   |  |
|  |   Bottom-right quarter             Ctrl+Win+Alt+K                   |  |
|  |   Left third                       Win+D                    warning |  |
|  |   Centre third                     Ctrl+Win+Alt+F                   |  |
|  |   Right third                      Ctrl+Win+Alt+G                   | v|
|  +---------------------------------------------------------------------+  |
|  -----------------------------------------------------------------------  |
|  Right half    was Ctrl+Win+Alt+Right                                     |
|  Enter: change    Delete: back to default    Tab: buttons    Esc: close   |
|                                                                           |
|  [Reset all]    1 duplicate: give one of them another key  [Cancel] [Apply] |
+---------------------------------------------------------------------------+
```

`#` at a row's left edge is the change bar. `^ # v` is the scroll thumb.

The list has 14 lines in view and scrolls. Every line is one of two kinds, both `LINE_H` high:

- **group line**: the group's name. Not selectable.
- **row**: label, shortcut, state word.

Groups and rows, with the file as it ships (section 4 says where each comes from):

| Group | Rows | Label of a row |
| --- | --- | --- |
| Shared modifier | 1 | `Modifier, held with every key` |
| Snapping | 28, in the order of `SnapKeys` | the layout's `label` from `Snap.Layouts`: `Left half`, `Whole work area`, ... |
| Layouts | 6, in the order of `SnapSplitKeys` | the split's `label` from `SnapSplit.Splits`: `Top and bottom`, `25% \| 50% \| 25%`, ... |
| Layout picker | 1 | `Open the layout picker` |
| Saved arrangements | 6, in the order of `SnapSaveKeys` | `Bring back arrangement 1`, ..., `Save arrangement 1`, ... |
| Shortcut editor | 1 | `Open this window` |

A row whose action the libraries have no label for (a function of Dan's own in a table) shows the action
as written in the file (`MyFunction`). A group with no row is not shown.

**The shortcut column** shows the chord as a person reads it (`Shortcut.Text`, section 4.3): modifiers
spelled out, joined by `+`. The modifiers and their `+` signs are drawn in `text2`, the last key in `text`
and semi-bold. Almost every row has the same modifiers; the key that differs is what the eye finds.

**The state word**, right-aligned in the row, the first that applies:

| Word | Colour | When |
| --- | --- | --- |
| `duplicate` | `danger` | the pending chord is also the pending chord of another row (block) |
| `not possible` | `danger` | any other block (section 7) |
| `warning` | `warn` | at least one warning |
| `changed` | `accent` | the pending key string differs from the file's (section 4.8) |
| `read-only` | `text2` | the editor does not change this row (section 4.5) |
| (nothing) | | otherwise |

A changed row also has the **change bar**: `BAR_W` wide, full line height, `accent`, at the list's inner
left edge. So a changed row with a warning shows both.

### 3.2 Under the list

- **Detail line.** About the current row (section 3.5), or the row under the pointer when there is no
  current row. Left: the row's label in `text`. After `HINT_GAP`: one text, the first that applies, in
  the colour of its finding (`danger`, `warn`, else `text2`):
  the texts of its findings, joined by two spaces (section 7); `was Ctrl+Win+Alt+Right` (changed);
  `default: Ctrl+Win+Alt+Right` (unchanged but not the default); the read-only reason (section 4.5);
  for an own chord `has its own modifiers, does not follow the shared one`; nothing.
  No row: `43 shortcuts in hotkeys.ahk` in `text2`.
- **Hint line**, `text2`: `Enter: change    Delete: back to default    Tab: buttons    Esc: close`.
- **Buttons.** Left: `Reset all`. Right: `Cancel`, `Apply`. Between them, right-aligned against Cancel,
  the **summary**: `No changes` (`text2`); `3 changed`; `3 changed, 1 warning` (`text2`);
  `1 duplicate: give one of them another key` or the first block's text (`danger`).
  `Apply` is the primary button (filled `accent`). It is disabled while there is any block, or nothing
  to apply. There is something to apply when at least one row is changed, or when the file differs from
  the file the running script was started with (section 8.6).

The intro line above the list is replaced by a **banner**, same rectangle, when there is something the
user must know: in `danger`, why the whole list is read-only (section 4.5) or that an Apply was undone
(sections 8.1 to 8.3); in `warn`, that `hotkeys.ahk` was changed after the script started (section 8.6)
or while the window was open (section 8.5).

### 3.3 The capture card

Over the middle of the list while a chord is being recorded:

```
        +----------------------------------------------------------+
        |  Right half                                              |
        |  Press the new shortcut                                  |
        |                                                          |
        |  Ctrl+Win+Alt+...                                        |
        |                                                          |
        |  Now: Ctrl+Win+Alt+Right                                 |
        |                                                          |
        |                                                          |
        |  [Use default]                                 [Cancel]  |
        +----------------------------------------------------------+
```

- Line 1: the row's label, `text2`. Line 2, title font: `Press the new shortcut`; for the modifier row
  `Hold the new modifier keys, then let go`.
- The big line, `BIG` font, `accent`: what is held now, the keys joined by `+` as in the list, then
  `...` while only modifiers are held; `...` alone before any key; the whole chord once it is complete.
  In the confirm state it keeps the chord it asks about until another chord is complete.
- `Now:` and the row's pending chord, `text2`.
- Two message lines, word-wrapped, in the colour of the finding.
- Buttons: `Use default` (left; hidden when the pending key already is the default, or the row has no
  default), `Cancel`, and in the confirm state `Use it` (primary). They work by mouse; the keyboard
  belongs to the capture (section 6).

With a warning (the confirm state, section 6.2). The line under the box is the window's hint line:

```
        |  Left third                                              |
        |  Press the new shortcut                                  |
        |                                                          |
        |  Win+D                                                   |
        |                                                          |
        |  Now: Ctrl+Win+Alt+D                                     |
        |  Windows uses Win+D: show or hide the desktop. This      |
        |  shortcut would take its place.                          |
        |  [Use default]                       [Cancel]  [Use it]  |
        +----------------------------------------------------------+
           Enter: use it anyway    Esc: keep the old one    or press another
```

The hint line under the list changes with the state: `Esc: cancel` while listening; `Enter: use it
anyway    Esc: keep the old one    or press another shortcut` in the confirm state.

### 3.4 The question card

Same box, for the one question the editor asks. Closing with pending changes (Esc, Cancel, the close
button, Alt+F4): title `Discard 3 changes?`, line 1 `Edit shortcuts`, buttons `Keep editing` (current by
default) and `Discard`. Enter or Space presses the current button, Tab and the arrow keys switch, Esc is
`Keep editing`. With no pending change the window closes at once.

### 3.5 States of a row and of a button

| State | Row background | Extra |
| --- | --- | --- |
| idle | none (`listBg`) | |
| under the pointer | `tileHover` | detail line shows it when there is no current row |
| pressed (left button down on it) | `tilePressed` | |
| current (chosen with the keyboard) | `tileHover` | `S(RING)` ring in `focus` along the inside edge of the row |
| read-only | as above | label and shortcut in `text2`; a click or Enter does nothing |
| being captured | `tileHover` | the card is over the list |

| Button | idle | pointer over it | pressed | current by keyboard | disabled |
| --- | --- | --- | --- | --- | --- |
| ordinary | `tileHover`, text `text` | `tilePressed` | `tilePressed` | + `S(RING)` ring in `focus` | text `text2` |
| primary | `accent`, text `onAccent` | `accentSoft`, text `onSoft` | `accentSoft`, text `onSoft` | + ring in `focus`, `S(LINE)` inside the edge | `tileHover`, text `text2` (as an ordinary button that is off: never brighter than the buttons that are on) |

There is at most one current thing: a row, or a button. The first row is current when the window opens.
While a card is up (capture, confirm, the question) the three window buttons are drawn off: only the
card's buttons work then.

### 3.6 Sizes

All in DIP; a pixel size is `S(value)`. Positions are built by adding scaled sizes, as in the picker.

| Name | DIP | What |
| --- | --- | --- |
| `PAD` | 16 | client edge to content, left, right and top |
| `INTRO_H` | 20 | intro line or banner |
| `INTRO_GAP` | 10 | intro to the list |
| `LIST_W` | 528 | the list, frame included |
| `LINE` | 1 | list frame, dividers, card frame |
| `LINE_H` | 28 | one list line (group line or row) |
| `LIST_LINES` | 14 | lines in view (a count) |
| `BAR_W` | 3 | change bar |
| `COL_LABEL` | 14 | label, from the list's inner left edge; a group name starts at 8 |
| `COL_KEYS` | 230 | shortcut, from the list's inner left edge |
| `STATE_W` | 84 | state word, right-aligned, ends `STATE_GAP` before the scroll area |
| `STATE_GAP` | 8 | |
| `SB_AREA` | 14 | scroll area at the list's inner right edge |
| `SB_W` | 6 | scroll thumb, centred in the scroll area; at least `SB_MIN` 24 high |
| `RING` | 2 | keyboard focus ring |
| `FOOT_GAP` | 12 | list to divider |
| `FOOT_PAD` | 8 | divider to detail line |
| `TEXT_H` | 20 | detail line, hint line |
| `HINT_GAP` | 12 | label to the text after it |
| `BTN_GAP_TOP` | 12 | hint line to buttons |
| `BTN_H` | 30 | button |
| `BTN_PAD` | 14 | text to button edge, left and right; a button is at least `BTN_MIN` 76 wide |
| `BTN_GAP` | 8 | between buttons, and between the summary and Cancel |
| `PAD_BOTTOM` | 16 | buttons to client edge |
| card width x `CARD_H` | the list's width x 230 | card, centred in the list rectangle (as wide as the list, so no cut-off row shows beside it) |
| `CARD_PAD` | 16 | card edge to its content |
| `BODY`, `TITLE`, `BIG` | 12, 15, 20 | font heights |

Client width = `2 * S(PAD) + S(LIST_W)`. Vertical stack, each a scaled size: `PAD`, `INTRO_H`,
`INTRO_GAP`, `LINE`, `LIST_LINES * LINE_H`, `LINE`, `FOOT_GAP`, `LINE`, `FOOT_PAD`, `TEXT_H`, `TEXT_H`,
`BTN_GAP_TOP`, `BTN_H`, `PAD_BOTTOM`.

| | 100% (96 DPI) | 125% (120) | 150% (144) |
| --- | --- | --- | --- |
| Client | 560 x 559 | 700 x 699 | 840 x 840 |
| List rectangle at, size | 16, 46, 528 x 394 | 20, 58, 660 x 492 | 24, 69, 792 x 592 |
| List line | 28 | 35 | 42 |

Card stack: `CARD_PAD`, label `TEXT_H`, title 24, 8, big line 40, 4, `Now:` `TEXT_H`, 6, two message
lines of 18, 10, `BTN_H`, `CARD_PAD`.

The window's outer size is `AdjustWindowRectExForDpi` of the client size for the window's styles and the
monitor's DPI. If the work area is lower than the outer height plus `S(16)`, `LIST_LINES` drops by whole
lines until it fits, to no less than 6.

Position at opening: centred on the work area of the monitor of the window that was active, never left
of or above the work area. A second opening while the script runs puts it where it last was, if that is
still on a monitor.

### 3.7 Text

Fonts as the picker's: face `Segoe UI`, `CreateFontW`, `lfQuality` 5, negative `lfHeight`. **body**
`-S(12)` weight 400; **bold** `-S(12)` weight 600 (group names, the last key of a shortcut); **title**
`-S(15)` weight 600 (card title); **big** `-S(20)` weight 600 (the card's chord). All text is one line,
`DT_NOPREFIX`, `DT_END_ELLIPSIS` where it can be too long, vertically centred in its rectangle; the two
message lines of the card use `DT_WORDBREAK`. Label and shortcut of a row stand on one baseline (same
height, same font size). Characters outside ASCII are written with `Chr()`.

### 3.8 Colours

The picker's palette (`SnapPicker.Palettes`, `picker-design.md` section 2.7), chosen the same way: the
setting `SnapPicker.Theme` (`"auto"` follows `AppsUseLightTheme`), read at every opening. One theme
setting for both panels. Tokens used: `panelBg`, `panelBorder`, `text`, `text2`, `divider`, `tileHover`,
`tilePressed`, `focus`, `thumbBorder`, `accent`, `onAccent`, `accentSoft`, `onSoft`, `zoneSoft`. Four more,
the editor's own:

| Token | Light | Dark | Used for |
| --- | --- | --- | --- |
| `listBg` | `FFFFFF` | `0F0F0F` | list background (the picker's `thumbBg`) |
| `warn` | `9D5D00` | `FCE100` | warning texts, the state word `warning` |
| `danger` | `C42B1C` | `FF99A4` | block texts, `duplicate`, `not possible`, the error banner |
| `scroll` | `8C8C8C` | `7A7A7A` | scroll thumb (`text2` while dragged or under the pointer) |

Where each goes: client `panelBg`; list frame and the divider `divider`; list inside `listBg`; card
`panelBg` with a `S(LINE)` ring in `thumbBorder`. Every shape is a filled rectangle in one palette colour;
only text has blended pixels. `warn` and `danger` are the Windows 11 caution and critical text colours.

### 3.9 The window

`Gui("-MinimizeBox -MaximizeBox -DPIScale", "Edit shortcuts")`, created inside `Win32.EnterPhysical()`
(per-monitor-v2), at the first opening, kept hidden afterwards. No child controls: one off-screen bitmap,
`FillRect` and `DrawTextW` only, `BitBlt` to the window, as `picker-design.md` section 4 describes. The
list is drawn clipped to its inner rectangle (`IntersectClipRect`, then `SelectClipRgn(dc, 0)`).

- `DwmSetWindowAttribute`: 20 (`USE_IMMERSIVE_DARK_MODE`) = 1 in the dark theme, else 0; 35
  (`CAPTION_COLOR`) = `panelBg`; 34 (`BORDER_COLOR`) = `panelBorder`; colours as COLORREF. Set at every
  opening, after the theme is read.
- `Snap.Exclude[hwnd] := "editor"`: no snap key, layout, saved arrangement or picker ever acts on it.
- `ImmAssociateContextEx(hwnd, 0, 0)`: nothing to type into.
- `WM_SYSCOMMAND` with `SC_KEYMENU` returns 0: the Alt that opened the window must not open its menu.
- `WM_DPICHANGED` (moved to a monitor with another scale, or the scale changed): fonts, geometry and
  bitmap are rebuilt for the new DPI, the window takes the suggested top-left corner and its own new
  outer size. A capture is cancelled first.
- `WM_DISPLAYCHANGE`: if the window is no longer on any monitor, it is centred on the primary one.
- Fonts, bitmap and DC are deleted in an `OnExit` function (select the DC's own font back first, as the
  picker does).

## 4. `hotkeys.ahk`: what the editor reads and writes

### 4.1 The lines it knows

The editor reads the file as text and looks for these lines. Everything else (settings such as
`Snap.Notify`, comments, blank lines) is ignored and never changed. Patterns are AutoHotkey `RegExMatch`
patterns on one line without its line ending; `KEY` stands for `[^"`\s]+` (no quote, no backtick, no
white space) and `EOLC` for `\s*(?:\s;.*)?` (nothing, or a comment).

| Line | Pattern | Rows |
| --- | --- | --- |
| modifier | `^(\s*SnapModifier\s*:=\s*")([\^#!+]*)(")` then `EOLC$` | the modifier row |
| picker key | `^(\s*SnapPickerKey\s*:=\s*")(KEY)(")` then `EOLC$` | one |
| editor key | `^(\s*ShortcutEditorKey\s*:=\s*")(KEY)(")` then `EOLC$` | one |
| table start | `^\s*(SnapKeys\|SnapSplitKeys\|SnapSaveKeys)\s*:=\s*\[` then `EOLC$` | |
| row of `SnapKeys`, `SnapSplitKeys` | `^(\s*\[\s*")(KEY)(")(\s*,\s*)([A-Za-z_]\w*\|"[^"`]*")(\s*\]\s*,?)` then `EOLC$` | one each |
| row of `SnapSaveKeys` | `^(\s*\[\s*")(KEY)(")(\s*,\s*)("(?:save\|restore)")(\s*,\s*)(\d+)(\s*\]\s*,?)` then `EOLC$` | one each |
| table end | `^\s*\]` then `EOLC$` | |
| bind | `^\s*SnapBindHotkeys\(\s*SnapModifier\s*,\s*SnapKeys\s*\)`, `SnapSplitBind\(\s*SnapModifier\s*,\s*SnapSplitKeys\s*\)`, `SnapSaveBind\(\s*SnapModifier\s*,\s*SnapSaveKeys\s*\)`, `SnapPickerBind\(\s*SnapModifier\s*,\s*SnapPickerKey\s*(?:,\s*SnapKeys\s*)?\)`, `ShortcutEditorBind\(\s*SnapModifier\s*,\s*ShortcutEditorKey\s*(?:,\s*A_LineFile\s*)?\)`, each then `EOLC$` | |

Inside a table (between its start line and its end line), a line is a row, or blank, or a comment
(`^\s*(;.*)?$`), or it is **not recognised**.

Comments follow AutoHotkey's own rule, which was measured (section 12, B5): a `;` at the start of a line
or after white space starts a comment **even inside a quoted string**. A key string never contains white
space, so a `;` key (`[";", ...]`) is safe and was checked.

With the file as it ships these patterns find the modifier line, 28 + 6 + 6 rows, the picker key and four
bind lines (checked against the file with a script). The editor section the build adds brings the 43rd
row.

### 4.2 Key strings: plain keys and own chords

Today a row's key is always pressed with `SnapModifier`. Dan presses a whole chord in the editor, and it
may use other modifiers than the shared one (Ctrl+Alt+P for the picker). So a key string may now carry its
own modifiers:

| Key string | Means | Bound as |
| --- | --- | --- |
| `"Left"`, `"u"`, `","` | plain key | `SnapModifier` + the key (as today) |
| `"^!q"`, `"#+Left"` | own chord: one or more of `^ # ! +`, each once, then the key | the string itself |
| `"$F13"` | own chord with no modifier: the key alone | the string itself (`$` is AutoHotkey's "use the keyboard hook" prefix and changes nothing else) |

A string of one character is always a plain key (`"+"` is the plus key). Anything else in front of the
key (`<`, `>`, `*`, `~`, `$` together with a modifier), ` & `, ` up` or a space makes the string
**unsupported**: the row is read-only.

The key part is a name AutoHotkey knows (`GetKeyVK(name) || GetKeySC(name)` is not 0). The editor writes
the name `GetKeyName` gives for the pressed key (`Left`, `PgUp`, `NumpadEnter`, `F13`, `Volume_Mute`,
lower-case letters). A key whose name is one of `^ # ! + < > * ~ $ & "`, a backtick, or not ASCII (a letter of
another keyboard layout) is written as `vkNN` (two hex digits), which AutoHotkey accepts wherever it
accepts a name. `;` `,` `.` are written as they are.

What the editor writes for a captured chord: if its modifiers are exactly the pending shared modifier, the
plain key; else the modifiers in the order `^ # ! +` and the key; with no modifier, `$` and the key.

The modifier line holds zero or more of `^ # ! +`, each once. The editor writes them in the order
`^ # ! +` and never writes an empty one or Shift alone (section 6.4).

### 4.3 One place that understands key strings (`lib/shortcut.ahk`)

New, small, included by `lib/snap.ahk`. The four bind functions, the picker's key hints, the empty-slot
tooltip of the saved arrangements and the editor all go through it, so they cannot disagree.

| `Shortcut` member | Meaning |
| --- | --- |
| `Parse(str)` | `{ok, own, mods, key, why}`: `mods` as written; `own` true for an own chord; `ok` false with `why` (`unsupported`, `unknown key`) |
| `Hotkey(modifier, str)` | the string for `Hotkey()`: an own chord itself, a plain key as `modifier str` |
| `Key(str)` | the key without modifiers (`Left`), for the `"~*" key " up"` hotkeys of the layouts and the saved arrangements |
| `Text(hotkey)` | `Ctrl+Win+Alt+Left`: modifiers spelled out in the order written, joined by `+`; a one-character key upper-cased; `Escape` as `Esc`, `PgUp` / `PgDn` as `Page Up` / `Page Down`, `_` as a space, `vkNN` as its `GetKeyName`; other names as written. For today's keys the result is what `SnapPicker.BuildHints` and `SnapSaveBind` produce now |
| `Id(hotkey)` | for comparing chords: the modifiers sorted, the key's virtual-key code and scan code. `^#!u` and `#^!U` have the same id |
| `Mods(keysDown)` | the modifier symbols for a set of key names (`LControl`, `RWin`, ...): left and right are the same modifier |
| `Register(hotkey)`, `Bound` | every bind function reports each shortcut it registered (not the key-up helpers of the layouts); `Bound` is the list (section 4.6) |

Changes in the bind functions, no change for plain keys:

- `SnapBindHotkeys`, `SnapSplitBind`, `SnapSaveBind`, `SnapPickerBind`: `Hotkey(Shortcut.Hotkey(modifier,
  row[1]), ...)` in place of `Hotkey(modifier row[1], ...)`, then `Shortcut.Register(...)`.
- `SnapSplitBind`, `SnapSaveBind`: the release hotkey is `"~*" Shortcut.Key(row[1]) " up"`, and
  `SnapSplit.Held` / `Released` are keyed by that key.
- `SnapPicker.BuildHints`, `SnapSave.SaveKeys`, the picker's own key (`SnapPicker.Key`, used by its
  held-key guard): through `Shortcut.Text` and `Shortcut.Key`.
- One meaning changes: `"+Left"` in a table used to be Shift added to the shared modifier. It is now
  Shift+Left alone. No row of the shipped file is written that way.

### 4.4 Rows: identity, labels, defaults

A row's **id** is where it comes from: `modifier`, `picker`, `editor`, or `SnapKeys/SnapLeftHalf`,
`SnapSplitKeys/SnapSplitTopBottom`, `SnapSaveKeys/restore/1` (table, then the action text as written,
quotes removed). Two rows with the same id (two keys for one action) get `#2`, `#3` in file order.

Labels: for `SnapKeys`, the action without a leading `Snap` (or the quoted name) looked up in
`Snap.LayoutIndex`; for `SnapSplitKeys`, without `SnapSplit`, in `SnapSplit.SplitIndex`; for
`SnapSaveKeys`, `Save arrangement N` or `Bring back arrangement N`. Not found: the action text.

**Defaults** are a table in the editor: id to key string, for the 43 rows of the shipped file (`modifier`
`^#!`, `SnapKeys/SnapLeftHalf` `Left`, ..., `picker` `Space`, `editor` `s`). A row whose id is not in it
has no default: Delete and `Use default` do nothing for it, `Reset all` leaves it alone. A test keeps the
table and the shipped file equal (section 11, E1).

### 4.5 What it does not recognise: read-only, never a guess

| What is in the file | Shown as |
| --- | --- |
| a line inside a table that is neither a row, blank nor a comment (a row over two lines, two rows on one line, a key from a variable or an expression) | a read-only row in that place; label: the line's text, trimmed; shortcut column empty; reason `line 23 is written in a form the editor does not change` |
| a row whose key string is unsupported (section 4.2) | read-only row; shortcut column: the string as written; reason `"<^q" is written in a form the editor does not change` |
| a row whose key name AutoHotkey does not know | an ordinary row; shortcut column: the string as written; block `AutoHotkey does not know the key "Lefft"`. Capturing a new key repairs it |
| a table that never ends, a table name that occurs anywhere else outside comments (assigned twice, `SnapKeys.Push(...)`) except in its bind line and in `SnapPickerBind`, a table without exactly one bind line in the known form after it | every row of that table read-only; reason `SnapKeys is also changed on line 61` / `SnapSplitKeys is not bound with SnapModifier (line 58)` |
| `SnapPickerKey` or `ShortcutEditorKey` assigned in another form or more than once, or without its bind line | that row read-only, same kind of reason |
| `SnapModifier` missing, assigned twice, or not in the form of section 4.1 | **the whole list read-only**; banner `SnapModifier is written in a form the editor does not know (line 11).` |
| the file is missing, cannot be read, or is not valid UTF-8 (decoding and encoding it again does not give the same bytes) | whole list read-only, with what could be read; banner `hotkeys.ahk is not UTF-8 text.` / `hotkeys.ahk was not found.` |
| the script is compiled (`A_IsCompiled`) | whole list read-only; banner says so |
| the editor's reading and the running script disagree (section 4.6) | whole list read-only |

A read-only row is listed, takes part in the duplicate check when its chord is known, and is never
written. The detail line gives the reason. With the whole list read-only, Apply and `Reset all` are
disabled.

### 4.6 The cross-check with the running script

A line-by-line reader can miss what code does elsewhere. So the editor checks itself against the truth.
At script start `ShortcutEditorBind` keeps the bytes of `hotkeys.ahk` (the **start snapshot**) and
`Shortcut.Bound` holds every hotkey the bind functions really registered. At every opening, the editor
parses the start snapshot and compares the set of `Shortcut.Id` of its rows (read-only rows with a known
chord included) with the ids of `Shortcut.Bound`. If they differ, the whole list is read-only with the
banner `The editor reads hotkeys.ahk differently from AutoHotkey (2 shortcuts differ). Edit the file by
hand.` and the log names them.

### 4.7 Reading

`FileRead(path, "RAW")` into a buffer; text := `StrGet(buffer, "UTF-8")`; the UTF-8 check of 4.5 (a byte
order mark is kept as the first character). The text is split at `` `n ``; a `` `r `` at the end of a
line stays part of that line and is never touched (the patterns of 4.1 are matched against the line
without it), so CRLF, LF and mixed files keep every line ending.
The model keeps, per row: the line number, the offset and length of the key string in the line, the file
key.

### 4.8 Writing: a line-level edit

A row is **changed** when its pending key string differs from its file key string as text, ignoring
case. (A new shared modifier changes the chord of every plain row, but only the modifier line's string.)
For each changed row, one line changes:

1. The key string between its quotes is replaced by the pending key string.
2. **Alignment.** The white space after the key string is adjusted, spaces only, so that what follows
   stays in its column:
   - a table row: the action (pattern group 5) starts in the column where the action of most other rows
     of the same table starts (the largest such column on a tie). If the row is the table's only one, the
     column it had. At least one space stays. If the white space there contains a tab, it is left as it
     is.
   - a single line (`SnapModifier`, `SnapPickerKey`, `ShortcutEditorKey`) with a comment: the `;` stays in
     its column; at least one space stays before it (without it the `;` would not start a comment).
3. Nothing else changes: not another line, not a comment, not a line ending.

```
before      ["Left",    SnapLeftHalf],
PgUp        ["PgUp",    SnapLeftHalf],
q           ["q",       SnapLeftHalf],
Ctrl+Alt+Q  ["^!q",     SnapLeftHalf],
long        ["NumpadEnter", SnapLeftHalf],
back        ["Left",    SnapLeftHalf],            (byte-identical with "before")
```

The comments of the file describe the keys as shipped (`; U I`, `; F1 F2 F3 bring back`) and are not
rewritten. The build changes three of them once, by hand, so that they stay true whatever the keys are
(section 9), and adds one line to the file's header saying that comments describe the shipped keys.

**The editor checks its own work before anything is written.** The new text is parsed again with the same
reader and must give exactly the pending model: the same rows, every key equal to its pending key. The
line count must be the same, every unchanged line byte-identical, and every changed line must differ from
the old one only between the opening quote of the key string and the start of what follows it. If any of
this fails nothing is written and the window says `Internal error: the new file did not read back as
intended. Nothing was written.` with a `apply` log line that has the details.

## 5. Opening and closing

- **Ctrl+Win+Alt+S** (`ShortcutEditorKey := "s"`, bound with `SnapModifier`, so the modifier moves it too)
  and the tray menu item **Edit shortcuts...**, the first item of the menu, followed by a separator, and
  the menu's default item (a double-click on the tray icon opens the editor).
- Opening: read the theme and the file, build the model and the findings, lay out for the DPI of the
  monitor, render, place, show, take the focus (`SetForegroundWindow`, then `WinActivate` as the picker's
  fallback), present. Target: complete on the screen under 300 ms after the key.
- The key or the menu item while the window is open: the window is restored if minimized and activated.
  Nothing else changes; pending changes stay.
- **Closing** (Esc, `Cancel`, the close button, Alt+F4): with pending changes the question card of 3.4;
  without, or after `Discard`: the window is hidden, the pending changes are dropped, the file is not
  touched. The next opening reads the file again.
- S is free: no row of `hotkeys.ahk` uses it, and Windows 11 did nothing with Ctrl+Win+Alt+S on the VM
  (section 12, C). Win+S, Win+Shift+S and Win+Ctrl+S are Windows' own, but none is the three modifiers
  together.

## 6. Capture: recording a chord

### 6.1 How the keyboard is taken

Measured (section 12, A): an `InputHook` that suppresses every key records every chord, also the ones
Windows owns, and nothing reacts.

```ahk
ih := InputHook("L0")
ih.KeyOpt("{All}", "NS")          ; every key: tell the script, give it to nobody else
ih.OnKeyDown := ..., ih.OnKeyUp := ...
```

Four rules around it, each from a measurement:

1. **The script's hotkeys are suspended** (`Suspend(true)`) from the start of the capture to its end.
   Without it, a hotkey whose modifiers were already down fired instead of being recorded, and the
   key-up hotkeys of the layouts fired at every release. The state before the capture is restored
   afterwards (a script that was already suspended stays suspended). The tray icon is frozen for that
   time (`TraySetIcon(, , true)`), so it does not flash the "suspended" icon; the build checks this.
2. **The hook starts only when no key is down.** A key that is down when the hook starts has its release
   swallowed, and Windows goes on believing it is held (measured: Ctrl, Win and Alt stayed "down"). So
   the capture first waits, hotkeys already suspended, until `GetAsyncKeyState` shows no key from virtual
   key 8 to 254 down (15 ms timer). Normally the only key down is the Enter that started the capture;
   with no key down the wait is one tick. `GetAsyncKeyState`, not `GetKeyState`: the thread's own key
   state lagged behind in the measurement.
   After 3 s with a key still down: no capture, message `A key is held down (Shift). Let go and try
   again.`
3. **The hook stays until every key is up again** after the chord is complete (the **drain**), and for at
   most 1.5 s after the last key event. Otherwise the auto-repeat of the last key, with its modifiers
   swallowed, would reach the list as plain arrow keys or letters.
4. **The keyboard is never kept.** The capture ends at once, hook off and hotkeys back, when: the window
   stops being the foreground window (`WM_ACTIVATE` inactive, and a 100 ms timer that compares
   `GetForegroundWindow`); no key event came for 15 s (`ShortcutEditor.CaptureIdleMs`); the session is
   locked (`WM_WTSSESSION_CHANGE` after `WTSRegisterSessionNotification`); the display or DPI changes;
   the script exits. Every way out goes through one function that stops the hook, restores `Suspend` and
   unfreezes the icon.

Only the keyboard is taken. The mouse works: the card's buttons, and a click anywhere else in the window
cancels the capture.

### 6.2 States

| State | Card shows | Leaves when |
| --- | --- | --- |
| `wait` | as `listen` | no key is down: `listen`. 3 s: back to the list with the message of rule 2 |
| `listen` | the modifiers held now | a key that is not a modifier goes down: the chord is complete, see below. Esc with no modifier held: cancel |
| `confirm` | the chord and its warning | Enter with no modifier: accept. Esc with no modifier: cancel. Any other chord: judged again |
| `drain` | the list again; the row already has its result | every key is up, or 1.5 s without a key event: `list` |

A chord is the modifiers held (left and right are the same) when the first key that is not Ctrl, Alt,
Shift or Win goes down, plus that key (`GetKeyName` of its virtual key and scan code). When it is complete:

- a block of section 7 other than `duplicate`: the message is shown in `danger`, the state stays
  `listen`, the chord is not taken;
- a warning, or `duplicate`: `confirm`;
- the row's pending chord again (same `Shortcut.Id`): nothing changes, `drain`;
- no finding: accepted at once.

Accepted: the row's pending key becomes the key string of section 4.2, the findings of all rows are
computed again, `drain`. Cancelled: nothing changes, `drain`.

### 6.3 Why a duplicate can be accepted

To swap two shortcuts, one of them has to take the other's chord first. So a duplicate is accepted as a
pending state after a confirmation (`Centre third uses Ctrl+Win+Alt+F. Both rows will be marked until one
of them has another key.`), both rows show `duplicate`, and Apply stays disabled until it is resolved.

### 6.4 The modifier row

Its capture records modifiers only. The card shows what is held. The first release of a modifier ends
it: the result is the largest set that was held at once. A key that is not a modifier shows `Only Ctrl,
Win, Alt and Shift here` and is otherwise ignored (Esc alone still cancels). A set without Ctrl, Win or
Alt (Shift alone) shows `Needs Ctrl, Win or Alt` and the capture goes on. All four together is the
Office key warning and goes through `confirm`. A new shared modifier changes the chord of every plain
row at once, and all findings are computed again.

### 6.5 What cannot be recorded

- **Win+L** locks the PC and **Ctrl+Alt+Del** opens the security screen whatever a program does: Windows
  handles them below keyboard hooks. Both are blocks, so they can never be saved. On the VM neither can
  be tried: Windows ignores a sent Win+L (it was recorded as `Win+L` and nothing locked, with and without
  the capture), and a sent Ctrl+Alt+Del is not the real one either (it was recorded like any chord). With
  a real keyboard the PC locks; rule 4 ends the capture. Dan's checks M2 and M3 (section 11).
- Mouse buttons and the wheel. Keyboard only.
- A key the keyboard driver or the vendor's software handles itself (Fn, some media keys) never reaches
  AutoHotkey; nothing is recorded and the capture goes on.

## 7. Findings: conflicts shown before anything is saved

Computed for every row from its pending chord, at opening and after every change. A row can have several;
the state word shows the gravest, the detail line all of them. Chords are compared with `Shortcut.Id`.

| | Finding | Kind | Text (`X` = the chord, spelled out) |
| --- | --- | --- | --- |
| F1 | another row has the same chord | block | `Also the shortcut of Centre third` (the first other row, then `and 2 more`) |
| F2 | Win+L | block | `Win+L always locks the PC. Windows does not let a program take it.` |
| F3 | Ctrl+Alt+Delete (with or without Shift or Win) | block | `Ctrl+Alt+Delete always opens Windows' security screen.` |
| F4 | AutoHotkey does not know the key name | block | `AutoHotkey does not know the key "Lefft"` |
| F5 | the chord is in the list below | warning | `Windows uses X: <what it does>. This shortcut would take its place.` |
| F6 | all four modifiers | warning | `Ctrl+Win+Alt+Shift is the Office key: pressing those four opens Copilot or an Office program.` |
| F7 | no Ctrl, Win or Alt (nothing, or Shift only) | warning | `X has no Ctrl, Win or Alt. X would stop working as a normal key in every program.` |
| F8 | Ctrl or Alt, not both, no Win | warning | `Programs use Ctrl and Alt shortcuts themselves. X would no longer reach them.` |
| F9 | the chord is a key of `keyboard-keys.ahk` (`Shortcut.Keyboard`) | warning | `X is a keyboard key in keyboard-keys.ahk (Top Left Quarter). hotkeys.ahk would take it and that keyboard key would stop working.` |
| F9 | the same, for a row of `keyboard-keys.ahk` skipped at start because `hotkeys.ahk` already had its chord (`Shortcut.KeyboardSkipped`) | warning | `X is a keyboard key in keyboard-keys.ahk (Top Left Quarter). hotkeys.ahk has taken it, so that keyboard key does nothing.` |

F6 was seen on the VM: Ctrl+Win+Alt+Shift pressed alone opened the Copilot app (section 12, A). F7 is the
"bare key" of the brief: allowed, after the confirmation of section 6.2. F8 is a reminder, not a list:
which program uses which Ctrl or Alt chord is not something the editor can know. F9 (added with
`keyboard-keys.ahk`, see the README's "Keyboard keys"): the editor neither lists nor writes that file, and at
start a chord bound by both files stays `hotkeys.ahk`'s, so without the warning a row given such a chord would
silently take a keyboard key away. Once such a chord has been applied and the script restarted, that row of
`keyboard-keys.ahk` is skipped and not bound, so the editor also reads the skipped rows: the row that took the
chord keeps its warning, and so does any other row given that chord later.

**Chords Windows itself owns (F5).** One table in the editor, `ShortcutEditor.WindowsKeys`: rows of
`[hotkey, what it does]`. Source: Microsoft's page "Keyboard shortcuts in Windows", Windows 11, read
2026-11-18; the rows after "also" are from Microsoft's Game Bar, Magnifier, Narrator and virtual-desktop
pages as remembered and are checked against them in the build. `digit` is each of 0 to 9.

| Chord | Windows does |
| --- | --- |
| Win+A | quick settings |
| Win+B | focus the notification area |
| Win+C | Copilot (or search) |
| Win+D | show or hide the desktop |
| Win+E | File Explorer |
| Win+F | Feedback Hub |
| Win+G | Game Bar |
| Win+H | voice typing |
| Win+I | Settings |
| Win+J | Recall, or focus a Windows tip |
| Win+K | Cast |
| Win+M | minimize all windows |
| Win+N | notification centre and calendar |
| Win+O | lock the screen orientation |
| Win+P | choose a display mode |
| Win+Q, Win+S | search |
| Win+R | Run |
| Win+T | cycle through the taskbar's apps |
| Win+U | Accessibility settings |
| Win+V | clipboard history |
| Win+W | Widgets |
| Win+X | the Quick Link menu |
| Win+Y | switch input between Mixed Reality and the desktop |
| Win+Z | snap layouts |
| Win+digit | open or switch to the taskbar app in that place |
| Win+Left, Win+Right | snap the window to the left / right half |
| Win+Up, Win+Down | maximize / restore or minimize the window |
| Win+Home | minimize all windows but the active one |
| Win+Tab | Task View |
| Win+Space | next input language |
| Win+, | peek at the desktop |
| Win+. and Win+; | emoji panel |
| Win+/ | IME reconversion |
| Win+Pause | Settings, System, About |
| Win+PrintScreen | save a screenshot to Pictures |
| Win+Esc, Win+=, Win+NumpadAdd, Win+-, Win+NumpadSub | Magnifier: close, zoom in, zoom out |
| Win+Shift+Left, Win+Shift+Right | move the window to the next monitor |
| Win+Shift+Up, Win+Shift+Down | stretch the window to the top and bottom / restore it |
| Win+Shift+A | focus a Windows tip |
| Win+Shift+M | restore minimized windows |
| Win+Shift+R | record a region of the screen |
| Win+Shift+S | capture a region of the screen |
| Win+Shift+T | cycle backwards through the taskbar's apps |
| Win+Shift+V | cycle through notifications |
| Win+Shift+Space | previous input language |
| Win+Shift+Enter | a UWP app full screen |
| Win+Shift+digit | a new instance of the taskbar app in that place |
| Win+Ctrl+C | colour filters |
| Win+Ctrl+F | search for devices on the network |
| Win+Ctrl+Q | Quick Assist |
| Win+Ctrl+V | sound output in quick settings |
| Win+Ctrl+Enter | Narrator |
| Win+Ctrl+Space | the input method used before |
| Win+Ctrl+digit | the last active window of the taskbar app in that place |
| Win+Ctrl+Shift+B | wake the screen, restart the graphics driver |
| Win+Ctrl+Shift+digit | the taskbar app in that place as administrator |
| Win+Alt+B | HDR on or off |
| Win+Alt+D | date and time |
| Win+Alt+H | focus the voice typing keyboard |
| Win+Alt+K | mute the microphone in a call |
| Win+Alt+Up, Win+Alt+Down | snap the window to the top / bottom half |
| Win+Alt+Enter | taskbar settings |
| Win+Alt+digit | the jump list of the taskbar app in that place |
| Ctrl+Win+Alt+Shift+W, T, Y, O, P, D, L, X, N | the Office key: Word, Teams, Viva Engage, Outlook, PowerPoint, OneDrive, LinkedIn, Excel, OneNote |
| Alt+Tab, Alt+Shift+Tab, Ctrl+Alt+Tab | switch between windows |
| Alt+Esc, Alt+Shift+Esc | cycle through windows |
| Ctrl+Esc | Start |
| Ctrl+Shift+Esc | Task Manager |
| Alt+F4 | close the window |
| Alt+Space | the window's menu |
| PrintScreen, Alt+PrintScreen | capture the screen / the window |
| also: Win+Ctrl+D, Win+Ctrl+F4, Win+Ctrl+Left, Win+Ctrl+Right | virtual desktops: new, close, previous, next |
| also: Win+Ctrl+L | live captions |
| also: Win+Ctrl+M, Win+Ctrl+N, Win+Ctrl+O, Win+Ctrl+S | Magnifier settings, Narrator settings, on-screen keyboard, speech recognition |
| also: Win+Alt+G, Win+Alt+R, Win+Alt+M, Win+Alt+T, Win+Alt+PrintScreen | Game Bar: record the last 30 s, record, microphone, timer, screenshot |
| also: Win+F1 | help |

AutoHotkey takes every chord of this table away from Windows when it is bound (that is the warning), so
Apply stays possible. The list knows nothing about other programs' global shortcuts (PowerToys, another
script, a graphics driver); the editor says so nowhere and promises nothing about them.

## 8. Apply

### 8.1 The steps

`Apply` is enabled when there is no block and something to apply. Then, in this order, each step logged
with its time:

1. **Read again.** The file's bytes must equal the bytes the list was built from. If not: section 8.5.
2. **Build** the new text (section 4.8) and check it (the read-back check of 4.8).
3. **Back up.** `FileCopy(hotkeys.ahk, hotkeys.ahk.bak, 1)`. Fails: stop, `Could not write
   hotkeys.ahk.bak (<Windows' message>). Nothing was changed.`
4. **Write.** The new bytes to `hotkeys.ahk.tmp`, then `FileMove(tmp, hotkeys.ahk, 1)`. Fails: stop,
   delete the tmp file, same kind of message. The file is either the old or the new one, never half.
5. **Validate.** `"<A_AhkPath>" /ErrorStdOut=UTF-8 /Validate "<wrapper>"`, through `cmd /c` with
   stdout and stderr sent to a temporary file, hidden, waited for at most 5 s. The wrapper is a temporary
   file: `#Warn VarUnset, StdOut`, `#Warn Unreachable, StdOut`, `#Include <A_ScriptDir>\`, `#Include main.ahk`.
   Without it a load-time warning (a misspelled name) is a message box even under `/Validate`: the check
   hung on it for the 5 s and left the box open. With it the warning is a `==>` line in the output, and
   any `==>` line fails the check although AutoHotkey exits 0. On a timeout the whole process tree is
   killed (`taskkill /T`), not only `cmd`. Exit code 0 and no `==>` line: go on. Anything else
   (2 = a load error; a warning; a timeout): **put the backup back** (`FileCopy(bak, hotkeys.ahk, 1)`), keep the
   window and the pending changes, banner in `danger`: `AutoHotkey does not accept the new hotkeys.ahk,
   so it was put back as it was: hotkeys.ahk (23): Missing """`. The editor cannot cause a load error
   itself (it only writes key names between existing quotes), so this means the file, or another file of
   the script, was already broken; the banner's text is AutoHotkey's own first error line. When that line
   is in another file of the script (a mistake in `keyboard-keys.ahk`, which `main.ahk` includes), the
   banner names that file instead of blaming `hotkeys.ahk`: `AutoHotkey does not accept keyboard-keys.ahk,
   so hotkeys.ahk was put back as it was: keyboard-keys.ahk (25): ...`.
6. **Mark.** Write `hotkeys.ahk.applied`: time, number of changed rows, size and a checksum of the new
   file. The next instance reads and deletes it (section 8.3).
7. **Restart.** `Reload()`. Buttons disabled, summary `Restarting...`. A 3 s timer is armed (section 8.2).

Measured on the VM with the real `main.ahk` (section 12, B): the check takes 31 to 78 ms, the old
instance is gone 47 to 78 ms after the restart is asked for, the new one has run `hotkeys.ahk` 220 to
235 ms after it. Limit for the build: every new shortcut works under 1.5 s after the click on Apply.

### 8.2 The restart did not happen (the old instance is still alive)

When the new instance cannot load the script, AutoHotkey shows its own error box ("The script was not
reloaded; the old version will remain in effect") and the old instance goes on. Measured, section 12 B3.
After step 5 this should not happen, but the timer covers it: 3 s after `Reload()` the old instance is
still running, so it puts the backup back, deletes the marker, and shows the banner `The script did not
restart, so hotkeys.ahk was put back as it was.` The pending changes stay in the list.

Still running after 3 s can also mean the new instance is still loading (a slow disk, a virus scanner):
it replaces the old one only once it has loaded, and a roll-back then would leave it running the new
keys over the old file. So at 3 s the old instance first looks for the new one, an AutoHotkey process it
started: while that runs with no visible window (a load error shows AutoHotkey's box, a visible window),
it looks again every 0.5 s, up to 30 s after `Reload()`. Measured (`editor-keys.ahk slowload`, a 7 s
load): the new instance replaced the old one after 7.9 s and kept the new keys; with a load error
(`novalidate`) the roll-back came at 3.2 s.

**A put-back that fails** (the backup missing, or Windows refuses the copy, e.g. another program holds
the file) is said, never hidden: `AutoHotkey does not accept the new hotkeys.ahk (...), and putting
hotkeys.ahk.bak back failed (<Windows' message>). hotkeys.ahk is the new file: copy hotkeys.ahk.bak over
it by hand.` The same for the 3 s timer. Every copy goes through `CopyFile` and the write through
`MoveFileEx`, so the message is Windows' own (`FileCopy` and `FileMove` only say `Failed`).

**The backup of a read-only file.** `CopyFile` copies the read-only attribute and refuses to overwrite a
read-only file, so a read-only `hotkeys.ahk` would leave a read-only `.bak` that blocks every later
Apply. The attribute is taken off the `.bak` before and after the copy.

### 8.3 The restart happened: the new instance checks itself

`/Validate` only loads the script. A key name that AutoHotkey rejects when `Hotkey()` runs passes it
(measured: exit code 0 for `Hotkey("^#!Lefft", ...)`), and then the new instance has already replaced the
old one. So the new instance guards its own start:

- `scripts/shortcuts/shortcut-editor.ahk` is included before `hotkeys.ahk`. Its top-level code reads and **deletes**
  `hotkeys.ahk.applied`. The marker counts only if it is younger than 30 s and its size and checksum match
  the `hotkeys.ahk` on disk. If it counts, the instance is **armed**: an `OnError` function is registered.
- `ShortcutEditorBind`, the last line of `hotkeys.ahk`, means the start worked: disarm, and show the
  tooltip `Shortcuts saved: 3 changed. The script was restarted.` (2.5 s, like the other tooltips).
- An error thrown while armed (`Invalid key name`, anything else in a start after an Apply): the
  function puts the backup back, writes the marker again with `rolledback` and the error's message, and
  restarts once more. If the backup cannot be put back, a restart would meet the same error: it does
  not restart, and AutoHotkey's own error box shows the error. Measured with a stand-in script: the third instance was up 297 ms after the
  restart was asked for, with the old file (section 12, B4).
- The instance that finds a `rolledback` marker is not armed. It opens the editor with the banner `The
  new shortcuts did not load (Invalid key name: Lefft), so hotkeys.ahk was put back as it was.`

The marker is deleted the moment it is read, so the guard is armed for exactly one start. A later
`Reload` from the tray menu, with a hand-edited file, never touches the backup.

### 8.4 What the backup is

`hotkeys.ahk.bak` is the file as it was before the latest Apply, byte for byte. One generation. It is
what every roll-back copies back, and it is Dan's undo by hand. `hotkeys.ahk.bak`, `hotkeys.ahk.tmp` and
`hotkeys.ahk.applied` are git-ignored.

### 8.5 The file changed while the window was open

Step 1 finds other bytes than the list was built from (Dan saved the file in an editor meanwhile).
Nothing is written. The file is read again; each pending change is kept if its row still exists (same id)
with the file key it had, and dropped otherwise. Banner in `warn`: `hotkeys.ahk was changed by another
program. Nothing was saved. Look at the list again, then press Apply.` (with `2 of your changes no longer
fit and were dropped` when so).

### 8.6 The file differs from what the script was started with

At opening the file's bytes are compared with the start snapshot. If they differ (a hand edit not yet
loaded), the list shows the file, the banner says in `warn` `hotkeys.ahk was changed after the script
started. Apply restarts the script with the file as it is.`, and Apply is enabled even without a pending
change. With none, steps 2 to 4 are skipped: nothing is written and no backup is made. Then nothing is
ever put back either: if the check of step 5 fails, the file stays as Dan wrote it and the banner says
`AutoHotkey does not accept hotkeys.ahk: <its error line>. The script was not restarted.`; the marker
says `changed 0`, so the next instance is not armed, and the 3 s timer only reports. A roll-back happens
only after an Apply that wrote the file.

### 8.7 What a restart costs

The same as the tray menu's "Reload Script": windows this script snapped get their round corners back
(`Snap`'s `OnExit`), the picker and the layouts forget what they knew about the last press, tooltips
close. Saved arrangements are in their file and survive.

## 9. Files and API

```
lib/shortcut.ahk          new. class Shortcut (section 4.3). Included by lib/snap.ahk
scripts/shortcuts/shortcut-editor.ahk   new. #Include snap-picker.ahk; class ShortcutEditor; ShortcutEditorBind()
lib/snap.ahk, snap-split.ahk, snap-save.ahk, snap-picker.ahk      the bind functions and hints (section 4.3)
hotkeys.ahk               + the section below; three comments reworded; one header line
main.ahk                  + #Include scripts\shortcuts\shortcut-editor.ahk before hotkeys.ahk
.gitignore                + /hotkeys.ahk.bak  /hotkeys.ahk.tmp  /hotkeys.ahk.applied
test/editor-test.ahk      new. In process: reader, writer, findings, geometry, pixels
test/editor-keys.ahk      new. Separate process against a running main.ahk: the key, capture, Apply, restart
test/lib/editgeo.ahk      new. The geometry and palette of this document written out again, for the pixel checks
test/fixtures/hotkeys-*.ahk   new. Hand-edited shapes (section 11, E5)
test/vm.sh                `main` also sets SNAP_EDITOR_LOG
test/run-all.sh           + the editor's steps
test/capture-probe.ahk, capture-drive.ahk, capture-stop.ahk, reload-probe.ahk    the design stage's probes (section 12)
README.md, test/README.md     the editor, its key, its tests
docs/screenshots/shortcuts-*.png   the README's pictures
```

```ahk
; ---- shortcut editor ----------------------------------------------------------
; A window that lists every key of this file and changes them: it rewrites the key strings here and
; restarts the script (docs/shortcut-editor-design.md). Also in the tray menu: "Edit shortcuts...".
ShortcutEditorKey := "s"              ; opens the shortcut editor
ShortcutEditorBind(SnapModifier, ShortcutEditorKey, A_LineFile)
```

It must be the last section of `hotkeys.ahk`: reaching it is the sign that the file ran to its end
(section 8.3). `A_LineFile` is the path of `hotkeys.ahk` itself, so the editor edits the file that bound
it, wherever `main.ahk` is.

Comments reworded by hand, once: `SnapModifier := "^#!"   ; held with every key below. The shortcut
editor changes it, or change this line.`; `SnapPickerKey := "Space"   ; opens the picker`; and in the
file's second line: `The comments describe the keys as shipped; the shortcut editor changes the quoted
keys only. A key with its own modifiers ("^!q" = Ctrl+Alt+Q, "$F13" = F13 alone) ignores SnapModifier.`

`ShortcutEditorBind(modifier, key, file := A_ScriptDir "\hotkeys.ahk")`: binds the key
(`Shortcut.Hotkey`), adds the tray menu item, keeps the start snapshot, finishes the start check of
section 8.3. The window is created at the first opening.

| `ShortcutEditor` member | Meaning |
| --- | --- |
| `File` | the file it edits; `""` at bind = the environment variable `SNAP_EDITOR_FILE`, else the `file` argument |
| `LogFile` | JSON lines; `""` at bind = the environment variable `SNAP_EDITOR_LOG` (normally unset) |
| `Validate` | `true`; tests set `false` to reach section 8.2 |
| `CaptureIdleMs` | 15000 |
| `Open()`, `Close(force := false)`, `IsOpen`, `Hwnd` | as described; `Close(true)` discards without asking |
| `Read(text)` | the reader: `{rows, groups, readOnly, why, lines}` from a file's text, no window. `rows[i]`: `id`, `group`, `label`, `line`, `fileKey`, `key`, `default`, `editable`, `why` |
| `Write(model)` | the writer: the new text for a model with pending keys, or throws when the read-back check fails. No file is touched |
| `Findings(model)` | `Map` of row index to `[{id: "F1", kind: "block", text}]` |
| `Apply()` | section 8.1; returns the step it ended at |
| `Capture(row)`, `State` | starts a capture; `"list"`, `"wait"`, `"listen"`, `"confirm"`, `"drain"`, `"question"` |
| `Model`, `Cur`, `CurBy`, `Scroll`, `Items`, `Detail`, `Summary`, `Banner` | what is shown, for the tests |
| `Geometry(dpi, lines := 14)` | sizes and rectangles for a DPI without showing anything |
| `Defaults`, `WindowsKeys` | the tables of sections 4.4 and 7 |

Log lines (`ev`): `start` (`applied`, `rolledback`, `armed`), `open` (`ms`, `dpi`, `theme`, `rows`,
`readOnly`, `stale`), `capture` (`row`, `kind`, `waitMs`), `key` (`dir`, `name`), `chord` (`row`,
`hotkey`, `findings`, `outcome`: `accepted`, `confirm`, `refused`, `cancelled`), `captureEnd` (`why`),
`set` (`row`, `from`, `to`, `by`), `apply` (`step`, `ms`, `changed`, `code`, `stderr`), `rollback` (`by`,
`why`), `close` (`why`, `pending`).

Builder's notes, all but the last met while writing the probes: AutoHotkey names are case-insensitive, also
between a method and a property (`static Down()` and `static down := Map()` collide) and between a local
variable and a function (`fg` and `Fg()`); `Case` cannot be a function name; an `else` straight after a
`loop` or `for` belongs to the loop, not to the `if` above it; a `;` after a space starts a comment even
inside quotes; a window class in a WinTitle is case-sensitive (`AutoHotkeyGUI`); an `OnMessage` handler
sees every window of the script.

## 10. Keyboard and mouse in the list

`WM_KEYDOWN` returns 0 for every key, as in the picker. Every input handler starts with `Critical(1000)`.

| Key | Effect |
| --- | --- |
| Up, Down | previous / next row (group lines are skipped); stops at the ends. From a button: back to the row that was current |
| Page Up, Page Down | 13 rows up / down |
| Home, End | first / last row |
| Enter, Space, F2 | on a row: start its capture (read-only: nothing). On a button: press it |
| Delete, Backspace | the current row back to its default (pending, like any change) |
| Tab, Shift+Tab | the list (its current row), `Reset all`, `Cancel`, `Apply`, and around; disabled buttons are skipped |
| Left, Right | on a button: the previous / next enabled button |
| Ctrl+Enter | `Apply`, if enabled |
| Esc | close (section 5) |

The current row is always scrolled into view. Auto-repeat is allowed for the arrow and page keys only.

Mouse: a row under the pointer is highlighted. A click on a row (press and release on the same row)
starts its capture. A click on empty list area or a group line does nothing. The wheel scrolls three
lines per notch. The scroll thumb drags; a click in the scroll area above or below it scrolls a page.
`Reset all` sets every editable row with a default back to it, the shared modifier included, as pending
changes; nothing is asked, because nothing is written until Apply. Right, middle and extra buttons do
nothing.

Scrolling is in pixels. The thumb's height is `inner height * 14 / lines`, at least `S(SB_MIN)`; its top
is `scroll / (content height - inner height) * (inner height - thumb height)`, rounded. No thumb when
everything fits.

## 11. Test plan

Everything runs on the VM, under the rules of `picker-design.md` section 9: one host command under
`winvm lock` per batch that sends input or grabs the screen; leave 1280x800 at 100%, no AutoHotkey process
of yours running, the theme value as found. `test/vm.sh sync` copies a fresh `hotkeys.ahk` to the VM
before every run, so an Apply in a test never leaks into the next one. The capture tests must end with
every modifier up (`GetKeyState` of the eight modifier keys read from a fresh process), also when they
fail.

How things are measured:

- **Bytes.** Expected file contents are written out in the test (or made with the test's own
  search-and-replace on the shipped file), never produced with the editor's writer.
- **Keys** are sent from a separate process as a keyboard sends them: one event per key, modifiers first,
  60 ms apart, `SendLevel 1`, released in a stated order (`capture-drive.ahk` is the model).
- **What Windows did**: the foreground window, the list of visible top-level windows before and after,
  the editor's rectangle, as `capture-drive.ahk` does. A control run shows that the same checks see
  Windows react when no capture is on.
- **Pixels**: `test/lib/editgeo.ahk` paints the expected window from this document; every pixel of the
  client area outside the text rectangles is compared, as `pickgeo.ahk` does for the picker.
- **Time**: `QueryPerformanceCounter` in the sending process, to a screen grab or to the effect.

| # | What | Trigger | Pass criterion |
| --- | --- | --- | --- |
| E1 | The shipped file | `editor-test.ahk read` | 43 rows in the groups and order of section 3.1 with exactly those labels; every row editable; every key equal to `Defaults`; `Defaults` has no id the file lacks; no finding; the set of `Shortcut.Id` equals that of `Shortcut.Bound` in a script that included the file |
| E2 | Nothing changed, nothing changes | `editor-test.ahk write` | `Write` of an unchanged model gives the input bytes, for the shipped file as LF, as CRLF, with mixed endings, with a byte order mark and without a final newline |
| E3 | One change, one line | same | for each case of the table in section 4.8 and for the modifier line, the picker line, a `SnapSaveKeys` row, the `,` key to a letter, a letter to the backtick key (written `vkC0`), a plain key to `$F13`: the output equals the expected bytes; exactly one line differs; changing it back gives the input bytes |
| E4 | Every row changed at once | same | 43 changes: read back equals the pending model; all other lines identical; `/Validate` of a script that includes the result exits 0 |
| E5 | Shapes the editor does not know, one fixture each: a row over two lines; two rows on one line; a key from a variable; `SnapKeys.Push(...)` after the table; a table assigned twice; a bind call with `"^!"` in place of `SnapModifier`; a missing bind call; `SnapModifier := "<^>!"`; `SnapModifier` twice; keys `"<^q"`, `"~Left"`, `"a & b"`, `"Left up"`; a tab after a key; a file with one byte that is not UTF-8; no file | `editor-test.ahk shapes` | per fixture, the read-only scope (that row, that table, the whole list) and the reason text of section 4.5; `Write` leaves every read-only line untouched when other rows change, and refuses when the whole list is read-only; no file is written |
| E6 | The cross-check | same | a fixture whose table gets one more row from code after the literal: whole list read-only, the banner names 1 difference |
| E7 | Findings, table driven | `editor-test.ahk findings` | F1 across two groups, and between a plain key and an own chord that are the same chord; F2; F3 with and without Shift; F4; F5 for every row of `WindowsKeys` (a loop) and for none of the 43 defaults; F6 for the modifier row and for a row; F7 for `F13`, for `d`, for Shift+`a`; F8 for Ctrl+`c` and Alt+`x`, not for Ctrl+Alt+`x`; the shared modifier set to `#`: exactly the plain rows whose key is in the table are flagged; texts as in section 7 |
| E8 | `Shortcut` | `editor-test.ahk shortcut` | `Parse`, `Hotkey`, `Key`, `Text`, `Id` over a table of strings (plain, own, `$`, one character, unsupported, unknown); `Text` gives today's hints and tooltips for all 43 defaults (`Ctrl+Win+Alt+E`, `Ctrl+Win+Alt+F6`) |
| E9 | The bind functions with own chords | `vm.sh main` with a fixture `hotkeys.ahk` holding `["^!q", SnapLeftHalf]`, `["$F13", SnapRightHalf]`, `["^!1", SnapSplitTopBottom]`, `SnapPickerKey := "^!p"`; then `editor-keys.ahk own` | each chord does its action, exactly (frame on the cell, picker open); the same keys under Ctrl+Win+Alt do nothing; a held Ctrl+Alt+1 (three repeats) is one layout; the picker's footer shows `Ctrl+Alt+Q` for the left half. And the existing `snap-keys`, `split-keys`, `save-keys`, `picker-keys` runs pass unchanged with the shipped file |
| E10 | Geometry arithmetic at 96, 120, 144, 168, 192 DPI, no window | `editor-test.ahk geometry` | the client sizes and list rectangles of section 3.6 at 96, 120, 144; at every DPI all list lines the same height, no two items overlap, everything inside the client area; with a work area 500 DIP high, `LIST_LINES` is the largest count that fits and at least 6 |
| E11 | The list, pixel check, light and dark | D1, D3, D4: `editor-test.ahk pixels` | every compared pixel a palette colour in its place: idle, a row under the pointer, pressed, current by keyboard (ring), a changed row (bar, `changed`), a duplicate pair, a warning, a read-only row, scrolled to the end (thumb at the formula's place), each button state, the banner; a pixel in the title bar is `panelBg`; the other palette as a control must fail |
| E12 | The cards, pixel check | same | capture card in `listen` with nothing held, with Ctrl+Win held, in `confirm` with a two-line warning, with a block message; the question card; texts as in sections 3.3, 3.4 and 7 |
| E13 | Sharp after a live scale change | D4-live (started at D1, display switched to D4), and started at D4, switched to D1 | `GetDpiForWindow` 144 (96); client 840 x 840 (560 x 559); E11's idle check passes |
| E14 | Theme | `editor-test.ahk theme` | `SnapPicker.Theme` forced dark and light; `"auto"` follows `AppsUseLightTheme` at the next opening; title bar colour follows; the registry value is put back |
| E15 | Keyboard in the list | `editor-test.ahk keys` | after each key of section 10 the current row or button is the stated one and visible; Down from the last row of a group skips the group line; Page Down from row 1 lands on row 14; End scrolls to the end; Tab order with Apply disabled skips it; Delete on a changed row makes it unchanged; Esc with no change closes; with one change the question card, Esc keeps editing, `Discard` closes and the file's bytes and time stamp are unchanged |
| E16 | Mouse | `editor-keys.ahk mouse` | a click on row 5 opens its card; a click on a group line or a read-only row opens nothing; one wheel notch scrolls three lines; the thumb dragged to the bottom shows the last row; a press on a row released on another does nothing |
| E17 | Opening | `editor-keys.ahk open` | Ctrl+Win+Alt+S as separate key events: the window is the foreground window, centred on the work area, complete on the screen under 300 ms (30 openings; median and worst printed); the key again: still one window, still pending; the tray menu's first item is `Edit shortcuts...` and it is the default item (`GetMenuString`, `GetMenuDefaultItem` on `A_TrayMenu.Handle`, in process) |
| E18 | The other features leave it alone | `editor-keys.ahk exclude` | with the editor active: Ctrl+Win+Alt+Left, +2, +F5, +Space: the editor's rectangle is unchanged, the picker does not open, the saved arrangement does not contain it |
| E19 | Capture: every chord of `capture-drive.ahk`'s parts `hotkey`, `win`, `windows`, `repeat` (43 cases: chords of this script in the six release orders, Win alone, 27 chords Windows owns or that have no modifier, right-hand modifiers, numpad and media keys, the key held with five repeats) | `editor-keys.ahk capture` | each recorded exactly as pressed (the card's chord and the `chord` log line); in every case: no `snap`, `split`, `save` or picker log line of `main.ahk`, the editor still the foreground window, no new top-level window, the editor not moved, the current row not moved by a repeat; all eight modifier keys up afterwards |
| E20 | The control for E19 | `editor-keys.ahk control` (the editor open, no capture) | Win alone opens Start or search; Win+R opens Run; Ctrl+Shift+Esc opens Task Manager; Ctrl+Win+Alt+Left fires the snap. So E19's checks can see a reaction. Everything opened is closed again |
| E21 | Keys down at the start | `editor-keys.ahk held` | Enter held and repeating while the capture starts, released, then Ctrl+Win+Alt+Q: `Ctrl+Win+Alt+Q` is recorded, `waitMs` over 100; Ctrl+Win+Alt held before the start, then Left, then released: nothing is recorded, no hotkey fires, all modifiers up afterwards; a key never released: after 3 s the message of 6.1 rule 2, hotkeys work again |
| E22 | Ways out | `editor-keys.ahk leave` | Esc: the row unchanged. Each of Esc, a click on `Cancel`, a click outside the card, another window activated, 15 s without a key (`CaptureIdleMs := 1000` in the test): the state is `list` within 200 ms, `A_IsSuspended` is 0, Ctrl+Win+Alt+Left then snaps a test window, and after "another window activated" a letter sent next arrives in that window (Notepad shows it) |
| E23 | Findings in the capture | `editor-keys.ahk confirm` | Win+E: `confirm` with F5's text; Enter: accepted, the row shows `Win+E`, `warning`. Again, then Esc: unchanged. Win+E then Ctrl+Win+Alt+Q without Enter: accepted at once as `Ctrl+Win+Alt+Q`. Win+L: `listen` with F2's text, nothing taken. The chord of another row: `confirm`, Enter, both rows `duplicate`, Apply disabled; the other row given a third chord: both clear, Apply enabled. F13 alone: F7's text, Enter, the pending key string is `$F13` |
| E24 | The modifier row | `editor-keys.ahk modifier` | Ctrl+Alt held and released (both release orders): pending `^!`, every plain row shows `Ctrl+Alt+...`, own chords unchanged; Shift alone: the message, still `listen`; a letter: the message, still `listen`; all four: `confirm` with F6; Win alone: accepted, and the rows whose keys are in `WindowsKeys` show `warning` (the count the test computes itself) |
| E25 | Apply, the good case | `editor-keys.ahk apply` | Left half to Ctrl+Win+Alt+Q, the picker to Ctrl+Alt+P, Apply: `hotkeys.ahk` equals the expected bytes (two lines differ from the shipped file), `hotkeys.ahk.bak` equals the shipped bytes, no `.tmp`, no `.applied`; another process id for `main.ahk` and no AutoHotkey dialog on the screen; the tooltip `Shortcuts saved: 2 changed. The script was restarted.`; Ctrl+Win+Alt+Q puts a test window exactly on the left half; Ctrl+Win+Alt+Left moves nothing; Ctrl+Alt+P opens the picker; all of it under 1.5 s after the click; the `apply` log has steps 1 to 7 with their times |
| E26 | Back to the shipped file | same | after E25: `Reset all`, Apply: `hotkeys.ahk` equals the shipped bytes exactly; `.bak` equals E25's file |
| E27 | Cancel writes nothing | `editor-keys.ahk cancel` | three changes, then each of `Cancel` + `Discard`, Esc + `Discard`, the close button + `Discard`: the file's bytes and time stamp unchanged, no `.bak` created, same process id |
| E28 | The check fails | `editor-keys.ahk badfile` | `main.ahk` running; the test then writes a `hotkeys.ahk` with a syntax error in a settings line. The editor opens with the "changed after the script started" banner; one key changed; Apply: `/Validate` exits 2; the file equals the test's broken file byte for byte (not the shipped one); the banner has AutoHotkey's error line with its line number; same process id; the old shortcuts work; the pending change is still in the list |
| E28b | The check meets a warning | `editor-keys.ahk warnkeys` | `main.ahk` running; the test appends to `keyboard-keys.ahk` a function that reads a name never assigned (a load-time warning, a message box by default). One key changed; Apply: the check fails in under 4 s, not at its 5 s limit; the banner names `keyboard-keys.ahk`, the line and the name; no checking AutoHotkey process is left; `hotkeys.ahk` equals the shipped bytes; same process id; the pending change is still in the list |
| E29 | An error when the new instance starts | fixture `hotkeys.ahk` with a line that throws once if a flag file exists and deletes it; the test creates the flag after the start, changes one key, Apply | the file ends equal to the fixture; three process ids were seen; the last instance is running, the editor is open with the "did not load" banner and the thrown message; no AutoHotkey dialog; the old shortcuts work; log: `rollback` with `by: new` |
| E30 | The restart does not happen | `Validate := false`, the broken file of E28, one key changed, Apply | AutoHotkey's "not reloaded" box appears (the test closes it); 3 s later the file equals the broken file the test wrote, the banner of section 8.2 is shown, same process id; log: `rollback` with `by: old` |
| E31 | The file changes while the window is open | `editor-keys.ahk race` | two pending changes; the test rewrites the file with another key in the row of one of them; Apply: nothing written (bytes equal the test's file), the banner of 8.5 with `1 of your changes no longer fit`, the other change still pending; Apply again writes it |
| E32 | The file cannot be written | the read-only attribute set on `hotkeys.ahk`, one change, Apply | the message of step 4 (or 3); the file unchanged; same process id; attribute removed afterwards |
| E33 | No leak, no stuck state | `editor-test.ahk gdi`; `editor-keys.ahk soak` | the script's GDI object count does not grow over 40 open / capture / close rounds at alternating DPI; after 30 captures ended in each way, `A_IsSuspended` is 0 and all modifiers are up |
| E34 | The README's pictures | `editor-keys.ahk shots` | `shortcuts-1-list.png`, `-2-capture.png`, `-3-warning.png`, `-4-dark.png` in `C:\ahk-gordon\out`, taken as section 13 says |

Manual, on Dan's PC, with a real keyboard:

| # | What | Pass |
| --- | --- | --- |
| M1 | Capture Ctrl+Win+Alt+Q, then Win alone, then Win+D, each by hand | recorded; Start does not open; the desktop is not shown; typing works afterwards |
| M2 | Press Win+L during a capture | the PC locks. After unlocking: the capture is over, nothing was recorded, the keyboard works, no modifier is stuck |
| M3 | Press Ctrl+Alt+Del during a capture, then Esc | the same |
| M4 | Hold the last key of a chord for two seconds | recorded once; the list does not scroll |
| M5 | Two monitors with different scales: drag the window from one to the other | sharp on both; the list keeps its place |

**What the independent verifier looks at.** Show mode: `test/vm.sh bg editor-test.ahk show=<what>
[theme=dark]` opens the window in a named state and keeps it until `test/vm.sh run editor-test.ahk stop`:
`list`, `changed` (two changed rows, one duplicate pair, one warning), `capture`, `capture:held` (Ctrl+Win
held), `confirm`, `question`, `readonly` (a fixture), `end` (scrolled to the end).

1. Each state, light and dark, at D1 and D4, zoomed: every edge one clean pixel step, text sharp, the
   two columns aligned, nothing clipped, the title bar one colour with the panel.
2. The window over a real desktop with real apps behind it: it reads as the picker's sibling.
3. By hand through `winvm viewer`: change a key, apply, use the new key.
4. D4-live: no blur (a 400% crop against the D4 crop).

**Not covered:** a real keyboard (M1 to M5); Win+L and Ctrl+Alt+Del as Windows handles them (sent ones
are not the real thing);
more than one monitor and mixed DPI (M5); the script running with UI Access or not elevated (UAC is off on
the VM); keyboard layouts other than US (`vkNN` keys are covered by E3 and E8 as text only); other
programs' global shortcuts; high-contrast themes; screen readers (the window is drawn, it has no
accessible tree, like the picker).

## 12. What the design stage measured

Windows 11 25H2, AutoHotkey v2.0.30, the test VM at 1280x800, 100%, 2026-11-18. The probes are kept:
`test/capture-probe.ahk` (a window with hotkeys of the same kinds as `main.ahk` and the capture of
section 6), `test/capture-drive.ahk` (presses chords at it from another process and reports what the
probe recorded and what Windows did), `test/reload-probe.ahk` (a sandbox script that rewrites its own
include and restarts).

**A. Recording a chord.**

| | Measured |
| --- | --- |
| A1 | With the capture as specified (hook on every key, suspended hotkeys, start only with no key down, drain): 50 cases. 46 chords or modifier sets recorded exactly as pressed: Ctrl+Win+Alt+Left in all six release orders, Ctrl+Win+Alt+1 / F1 / S (hotkeys of the probe, two with key-up hotkeys), F9 (a hotkey with no modifier), Win+D, E, R, X, M, A, S, 1, Tab, Left, Up, Space, Win+Shift+S, Win+Ctrl+D, Alt+Tab, Alt+Esc, Alt+F4, Alt+Space, Ctrl+Esc, Ctrl+Shift+Esc, Ctrl+Alt+Delete, PrintScreen, F5, Shift+A, Ctrl+Win+Alt+Shift+W, the right-hand Ctrl+Win+Alt+Right, NumpadEnter, Volume_Mute, two chords held with five repeats, Ctrl+Win+Alt+Q after an Enter that was down at the start, five modifier-only sets. 4 cases with nothing to record (Win alone, left and right; the four modifiers alone; modifiers held before the start). In all 50: no hotkey of the probe fired, the probe stayed the foreground window, no window opened, the probe did not move, no modifier was left down. Run three times with the same recordings; in the run started right after the VM had booted, one of the window checks flagged the first case (which one was not kept; the chord was recorded and no hotkey fired) |
| A2 | The control, no capture: Ctrl+Win+Alt+Left fired the probe's hotkey; Win alone made `SearchHost.exe` the foreground window; Win+R opened Run; Ctrl+Shift+Esc opened Task Manager. And, by accident of a broken probe build, Ctrl+Win+Alt+Shift alone opened the Copilot app ("Sign in to Copilot"). So the checks of A1 do see reactions |
| A3 | Without `Suspend`: with Ctrl+Win+Alt already down when the capture started, the hotkey fired and nothing was recorded; the key-up hotkeys (`~*1 up`, `~*F1 up`) fired in 3 of 3 cases. Chords pressed after the start were still recorded and did not fire: the hook holds the modifiers back, so the hotkey never matches. `Suspend` is what makes it certain |
| A4 | Starting the hook with Ctrl, Win and Alt down: the chord was recorded, their releases were swallowed, and all three read as down in the script afterwards. With the wait of 6.1 rule 2 the same case records nothing and leaves nothing down; the wait was 15 or 16 ms with no key down (one timer tick), 281 to 344 ms with keys down |
| A5 | `GetKeyState` for that wait missed an Enter sent 30 ms before the start (the capture then recorded the Enter's repeat as a chord); `GetAsyncKeyState` did not |
| A6 | Stopping the hook at the chord's key-down, no drain (20 cases): Start stayed closed and no modifier stuck, but key-up hotkeys fired and the key's repeats were free to reach the window. Hence the drain |
| A7 | Win+L, sent: recorded as `Win+L`, the PC did not lock. Sent with no capture: it did not lock either. Windows ignores a sent Win+L, so the VM cannot say what a real one does; section 6.5 and M2 |

**B. Checking and restarting.**

| | Measured |
| --- | --- |
| B1 | `AutoHotkey64.exe /ErrorStdOut=UTF-8 /Validate main.ahk` works in v2.0.30: exit code 0 for a good script, 2 for a syntax error, with `path (line) : ==> message` and a `Specifically:` line on stderr. It does not start the script and leaves a running `#SingleInstance Force` instance alone (5 of 5). Time: 31 to 78 ms for the real `main.ahk`, 94 to 156 ms through `cmd /c` with stderr to a file |
| B2 | Restart of the real `main.ahk` (`/restart`, which is what `Reload` runs): the old process is gone after 47 to 78 ms; the new instance's picker panel exists after 219 to 234 ms (5 runs) |
| B3 | A syntax error, not checked first, with `/restart` and with `Reload()`: AutoHotkey's box `Error: Missing """ ... The script was not reloaded; the old version will remain in effect.` stays on the screen and the old instance keeps running. A timer in it found itself alive after 3 s and put the backup back |
| B4 | A key name AutoHotkey rejects (`Hotkey("^#!Lefft", ...)`): `/Validate` exits 0. The new instance replaces the old one and throws `Invalid key name` in its start. With an `OnError` function armed for that start: no dialog, the backup copied back, a second restart, the third instance running with the old file 297 ms after the first restart was asked for. Without it: the new instance stays, half bound, with the bad file |
| B5 | `[";",  1],     ; a comment` loads. `["a ; b", 1]` does not (`Missing """`): the comment starts inside the string |

**C. The key and the frame.**

- Ctrl+Win+Alt+S with no script hotkey: no change of the foreground window, no new window, nothing on
  the screenshot. The same for K, /, F12, A and W. `s` is in no table of `hotkeys.ahk`.
- A captioned AutoHotkey window with `DwmSetWindowAttribute` 35 (caption colour) and 34 (border colour)
  set to the picker's `panelBg` and `panelBorder`, and 20 for dark: all three calls return 0, and the
  screenshots show a title bar in the panel's colour, light and dark, with Windows' round corners and
  shadow.

## 13. The README section

A new section after "The layout picker", in the README's style: `## The shortcut editor: change the keys`.
Outline: what opens it; the list; click or Enter, press the new keys, Win included; what the window warns
about; Apply (what it writes, the backup, the restart) and Cancel; own modifiers and the shared one;
read-only lines; the measured times. Plus one line under "Run it" and the `hotkeys.ahk` sentence there.

Pictures, taken on the VM by `editor-keys.ahk shots` and committed under `docs/screenshots/`:

| File | Shows |
| --- | --- |
| `shortcuts-1-list.png` | the list as it opens |
| `shortcuts-2-capture.png` | the card with Ctrl+Win held (`Ctrl+Win+...`), on a row already changed (so `Use default` shows) |
| `shortcuts-3-warning.png` | the card in `confirm` for Win+D, with the warning |
| `shortcuts-4-apply.png` | the end of the list, the picker changed to Ctrl+Win+Alt+P, Apply on |
| `shortcuts-5-dark.png` | the list in the dark theme with one changed row and a duplicate pair |

Each is cut to the editor's frame plus 40 px of wallpaper (642 x 671 at 100%), so the README shows the
window near its real size; no other window is opened for them.

Rules for them: the real wallpaper; no harness window, console or backdrop; no tooltip; no taskbar button
flashing (every window the test opens must have taken the focus once before the picture); the pointer
parked in the work area's top-right corner unless the picture shows a hover (this VM draws the pointer
into the screen image); the editor fully on the screen; the list of visible top-level windows checked
before the grab, as the other screenshot tests do.

## 14. Not in this version

Shortcuts of other scripts or programs; adding or removing a shortcut, or leaving an action without one;
mouse buttons and the wheel in a chord; left-only or right-only modifiers; a search box; undo beyond
`Cancel`, `Reset` and the one backup file; changing the other settings of `hotkeys.ahk`; rebinding without
a restart; a swap offered when a chord is taken; rewriting the file's comments.

## 15. Choices that are Dan's taste

Each has a default built in; none blocks the build.

1. The key: **Ctrl+Win+Alt+S**. One line in `hotkeys.ahk`, and editable in the editor itself.
2. A row may have **modifiers of its own** (section 4.2). The cheaper alternative: refuse any chord whose
   modifiers are not the shared one. Then the bind functions stay as they are.
3. **Apply closes the window**; a tooltip confirms after the restart. The alternative is to open it again.
4. A chord with **no modifier is allowed** after a confirmation, as the brief says, also for a letter.
5. A **duplicate blocks Apply** instead of taking the key away from the other row.
6. The window has a **real title bar** and a taskbar button, unlike the picker, because it stays open
   while Dan reads and tries things.
7. `Edit shortcuts...` is the tray icon's **double-click action**.
8. The group is called `Shortcut editor` (the brief said `Editor`).
9. The modifiers of a shortcut are drawn muted and the key strong.

## 16. What the build changed and measured

Built 2026-11-18 on the VM (Windows 11 25H2, AutoHotkey v2.0.30, 1280x800 at 100% unless said).

**Where the build differs from the sections above.**

- **Cross-check (4.6).** Section 4.5 wants a row over two lines read-only in its place, section 4.6 wants
  any difference with `Shortcut.Bound` to make the whole list read-only, and such a row is bound by
  AutoHotkey but has no chord the reader knows. The build counts a difference only for a chord the reader
  knows that AutoHotkey did not bind, or for more bound chords than there are rows the reader could not
  read (unrecognised lines, unsupported key strings).
- **The no-row detail line** says `42 shortcuts in hotkeys.ahk` (the modifier row is not a shortcut).
- **The question card** has a third line, `Nothing has been written to hotkeys.ahk.`, and `Keep editing`
  is the primary (filled) button, so Enter on the default choice is the safe one.
- **The capture card** shows only `Cancel` (and `Use default`) while listening, `Cancel` and `Use it` in
  the confirm state; `Use it` is the current button there, with the focus ring.
- **Group names** are drawn bold in `text`. The patterns of 4.1 are matched case-insensitively.
- **Log lines for the tests.** Besides the events of section 9: `model` (every row: id, label, chord as
  shown, pending and file key, state word, editable, reason, findings) at opening and after every change,
  and `view` (state, current item, summary, banner, detail, the card's big line and message, Apply on or off,
  DPI, theme) after every drawing, only when `SNAP_EDITOR_LOG` is set. The test reads the window through them.
- **Tests.** One VM script drives the real window (`editor-keys.ahk`: `list` E1/E17, `cancel` E15/E27,
  `apply` E25/E26, `modifier` E24, `conflicts` E23/E19 in part, `leave` E22/E17, `badfile` E28, `startfail`
  E29, `readonly` E5, `bom`, `rofile` E32, `changed` E31 in part, `novalidate` E30, `slowload`, `shots` E34),
  one runs in process (`editor-test.ahk`: E1 to E5, E7, E8, and `files`). `SNAP_EDITOR_VALIDATE=0` in
  the environment turns step 5 off, for E30. Not built: the pixel checks E11 to E13 (`editgeo.ahk`), E9 for
  own chords in the split and save tables (the picker's is tested), the full chord list of E19 and E20, E21
  (keys held at the start), E31's two-change form (the test drops a row under the current one instead),
  E33 (GDI soak), E14 (theme switching in process). The pictures were
  checked by eye at 100% (light and dark) and at 150% after a live scale change.

**Measured** (`editor-keys.ahk all`, 140 checks, all passed at D1 and at D4; `editor-test.ahk all`, 56 checks,
all passed):

| | Measured |
| --- | --- |
| Opening | median 37.5 ms at D1 and 30.1 ms at D4, worst 62 ms, over 10 openings each, from the hotkey's handler to the window shown and painted (the editor's own `open` line); the first opening, which creates the window, 81 ms |
| Apply | in the old instance 190 ms: read 0.2, build and read-back 3.4, backup 2.8, write 2.7, `/Validate` through `cmd` 172 to 181, marker 0.8 ms. From the click on Apply to the new instance's `start` line 442 to 636 ms (D1 and D4); the new key then snapped a window at the first try |
| Bytes | Apply of Left half and the picker (to Ctrl+Alt+P, its own modifiers): exactly those two lines differ from `hotkeys.ahk.bak`, equal to the test's own replacement; Ctrl+Alt+P then opened the picker and Ctrl+Win+Alt+Space did not; Reset all + Apply gave the shipped bytes back exactly; the modifier changed only the `SnapModifier` line |
| Roll-back by the check | a syntax error put in a settings line by hand while the script ran: `/Validate` exit 2, the banner quoted `hotkeys.ahk (11): Missing """`, the file put back byte for byte, same process, old keys working |
| Roll-back by the new instance | a line that throws once at start: three instances, the third opened the editor with `The new shortcuts did not load (test: thrown once at start)`, no AutoHotkey dialog, old keys working |
| Capture | Win+D and Win+E during a capture: the editor stayed the foreground window and no Explorer window opened; Win+L and Ctrl+Alt+Delete refused with their texts; Ctrl+Win+Alt+Shift+Q, Ctrl+Q and F13 alone asked first; every part ended with no modifier down |
| Ways out | another window activated: capture ended 23 to 58 ms later, hotkeys back (`A_IsSuspended` 0), and Ctrl+Win+Alt+Left snapped that window; idle: ended after 15.0 s; a click outside the card: ended |
| DPI | `main.ahk` started at 1280x800 100%, the editor opened once, the display switched to 1920x1080 150%: the next opening had `GetDpiForWindow` 144 and a client of 840 x 840, sharp (looked at) |

A first `run-all.sh D1` lost one `view` log line: the editor's `FileAppend` failed while the test held the
log open with `FileRead`, and the test waited for a state it had missed. The editor now retries a log write
five times and the test reads the log with `FileOpen` shared for writing; the three runs after that were
clean. The same run had one failure of `picker-keys.ahk` P8 (the pointer over the neighbouring cell when
the hover was read); it passed when run again, and no picker code it depends on changed.

Not verified by the build: what a real keyboard does (M1 to M5), the tray icon's look while suspended (it is
frozen with `TraySetIcon(, , true)`; not looked at), more than one monitor, the session-lock path of rule 4
(no lock on the VM).

**Review fixes (2026-11-18).** A code review and a look at the pictures found these; each is fixed and the
VM tests named check it.

- A file saved with a byte order mark was opened read-only as `not UTF-8 text`: `FileOpen` steps over the
  mark, so the bytes read were 3 short. Every read is now `FileRead(path, "RAW")` (also in the test, which
  had the same blind spot). `bom`, `files`.
- A read-only `hotkeys.ahk` left a read-only `.bak` that blocked every later Apply (section 8.2). `rofile`,
  `files`.
- A put-back that failed was reported as done (section 8.2). `files`.
- The file losing rows while the window was open could throw while drawing: the current row was an index
  into the old list. The current, last and hovered rows are now kept by id. `changed`, `files`.
- A start after an Apply that wrote nothing was armed although section 8.6 says it is not, so a broken
  hand-edited file restarted once more for nothing; it is no longer armed, and the `kind=failed` marker is
  gone.
- The 3 s timer could roll back under a new instance that was only slow to load (section 8.2). `slowload`.
- In the confirm state a modifier press overwrote the card's chord while Enter still took the old one; and
  the modifier row in confirm did not judge a new set. `conflicts`.
- Pictures: cut to the window; the card as wide as the list; the window's buttons drawn off while a card
  is up; the off Apply no brighter than the buttons that are on (it was in the dark theme); the first
  group is `Shared modifier`; the card writes chords as the list does (`Ctrl+Win+...`); a fifth picture of
  the main path (one change, Apply on), and the capture picture shows `Use default`.
