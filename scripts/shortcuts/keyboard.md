# QMK window keys

[← All shortcuts](../../README.md)

Dan's QMK keyboards (an Ergodox Infinity and two RGBKB Sols) have a block of window keys that send chords
no ordinary keyboard has: F13 to F24 with Ctrl, Shift and Alt. `keyboard-keys.ahk` binds those chords to
the same actions as the [window shortcuts](../windows/README.md), so a window key on the keyboard snaps the active window, arranges a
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
| F24 | layout: four-way (2 x 2) | [Update](../../docs/scripts.md#update-from-github) | the layout picker (again: closes it) |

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
- The Alt release race in [Snap one window](../windows/README.md#snap-one-window) applies to the Shift+Alt and Ctrl+Shift+Alt chords: a keyboard
  sends the whole chord in a few milliseconds, so Notepad may now and then show its access-key badges after
  one of them (press Esc).

On the test VM, with the chords sent by another program through a running `main.ahk`, every one of the 28
snap chords put Notepad and Explorer exactly on their cells (medians 8 and 5 ms, worst 42 ms), the six
layout chords filled the screen as Ctrl+Win+Alt+1 to 6 do, and Shift+Alt+F24 opened and closed the picker.
Held down past the keyboard's auto-repeat delay, a layout chord arranges once and Shift+Alt+F24 opens the
picker once and leaves it open (before this was fixed, every repeat of F24 opened or closed it again). The
VM's keyboard cannot hold F24 down, so the test marks the key as physically down itself (`test/README.md`,
`picker-keys.ahk hold`). Not tested: the real keyboards themselves.
