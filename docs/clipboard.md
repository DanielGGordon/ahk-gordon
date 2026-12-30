# Clipboard history

[← All shortcuts](../README.md)

Copy some text or a screenshot, copy something else, then press **Win+V** in the app where you
want to paste. This opens AutoHotkey's own history. Windows clipboard history can stay off.

- **With the rest of the shortcuts**, run `main.ahk`. Change Win+V in the shortcut editor or edit
  `ClipboardHistoryKey` in `hotkeys.ahk`. Ctrl+Win+Alt+V still snaps a window.
- **For clipboard history alone**, copy [`lib/clipboard-history.ahk`](../lib/clipboard-history.ahk) to
  the PC and double-click it with AutoHotkey v2. That single file has no other dependencies.
  Run just one version at a time. Exit it from the tray to give Win+V back to Windows.

![Win+V showing two layout thumbnails alongside text and a link](screenshots/clipboard-1-history.png)

*Press Win+V in the destination app. Click a clip or use the arrows and Enter. The blue row is the current selection.*

![Filtering by image with the first picture pinned](screenshots/clipboard-2-images.png)

*Type `image` to find pictures. Press Ctrl+P to pin the selected picture or click **Unpin** to remove its saved copy.*

## Picker shortcuts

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
