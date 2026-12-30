# Shortcut editor

[← All shortcuts](../../README.md)

Press **Ctrl+Win+Alt+S** or double-click the tray icon to see what each shortcut in
`hotkeys.ahk` does. Click a row, press the new keys and choose **Apply**. The editor
updates `hotkeys.ahk` and restarts the script.

You can also choose **Edit shortcuts...** from the tray menu or double-click
[shortcut-editor.ahk](shortcut-editor.ahk). The latter opens the editor in the running
`main.ahk` instance or starts it first if needed.

![The list of shortcuts, grouped by feature](../../docs/screenshots/shortcuts-1-list.png)
*The list as it opens: the shared modifier first, then the Snapping group. Scrolled down come Layouts,
Layout picker, Saved arrangements, Clipboard history and Shortcut editor (44 rows in all). The key that differs between rows
is drawn bold.*

![The card while Ctrl and Win are held](../../docs/screenshots/shortcuts-2-capture.png)
*A click on Left half (or Enter): the card shows what you hold, here Ctrl and Win. The next key that is
not a modifier completes the shortcut. Left half was already changed to Ctrl+Win+Alt+Q, so the card also
offers Use default.*

![Win+D for Left third: a warning](../../docs/screenshots/shortcuts-3-warning.png)
*Win+D for Left third: Windows uses it, so the editor asks first. Enter (or Use it) takes it anyway, Esc
keeps the old key, another shortcut is judged again.*

![The layout picker given Ctrl+Win+Alt+P, ready to apply](../../docs/screenshots/shortcuts-4-apply.png)
*The end of the list. The layout picker now has Ctrl+Win+Alt+P (`changed`; the line under the list says
what it was). One change and no conflict, so Apply is on.*

![Dark theme, one row changed, two rows with the same keys](../../docs/screenshots/shortcuts-5-dark.png)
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
[shortcut-editor-design.md](../../docs/shortcut-editor-design.md).

## Other key bindings

The editor changes [hotkeys.ahk](../../hotkeys.ahk). See [QMK window keys](keyboard.md) and
[script keys and updates](../../docs/scripts.md) for the other two key tables.
