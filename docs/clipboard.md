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

*Press Win+V in the destination app. Click a preview to paste immediately, or choose Copy to paste later in any app. The blue row is the keyboard selection.*

![Filtering by image with the first picture pinned](screenshots/clipboard-2-images.png)

*Type `image` to find pictures. Press Ctrl+P to pin the selected picture or click **Unpin** to remove its saved copy.*

## Read text from pictures

Copy a screenshot of a schedule, open **Win+V** in your notes and type `workshop`. The picture appears even if you never copied that word as text. Select it and press **Ctrl+O** to paste the recognized lines. **Enter** always pastes the original clip.

![Searching for workshop finds the room number in a picture of a conference schedule](screenshots/clipboard-4-ocr.png)

*The preview shows the words Windows found. Check names and numbers before relying on them.*

The script passes image data in memory to the OCR engine built into Windows. It reads pictures one at a time in the background. If a clip already contains text, **Ctrl+O** requests a separate reading of its picture. If you press **Ctrl+O** before recognition finishes, keep the row selected until it pastes. Close the panel to cancel.

Recognition needs an installed Windows OCR language. If reading fails, you can still paste the picture. Try a tighter crop or add language support in Windows and retry **Ctrl+O**. Recognized text stays in memory. On restart, the script reads pinned pictures again.

By default, `ClipboardOcr` skips pictures over 16 million pixels, stops a read after 20 seconds and keeps up to 20,000 characters in whole lines. Tiny lettering and light text on transparent backgrounds can be hard to recognize.

With [ScreenSnappy](../scripts/capture/README.md), finish editing with **Esc** before searching. Intermediate copies are excluded from history. ScreenSnappy keeps its own PNG files separately from Win+V.

## Paste several clips at once

Press **Ctrl+B** in the picker to reveal the numbers **1–9**. Press a number or click it to
paste that many entries from the top of the filtered list. You can cancel with **Esc**.
Outside this mode, typing a number searches as usual.

![Win+V in combine mode with nine numbered buttons and the newest copies first](screenshots/clipboard-3-batch.png)

*Press 3 to paste the newest three entries as a single block, in the order you copied them.*

If you copy `Check the projector`, then `Print name tags`, then `Share the agenda`, pressing
**Ctrl+B**, **3** pastes

```text
Check the projector
Print name tags
Share the agenda
```

The script sends one plain-text paste. It does not press Enter between lines, so it won't
submit each line separately in chat. If a clip has no text, the picker tells you which one
and leaves the destination alone. Paste a picture individually with **Enter**.

## Find earlier copies

Each row shows when you copied it, in local time. Copying the same item again refreshes its
timestamp. Pasting from history keeps the original time. Each opening starts at **Last 12 hours**.

- Choose **All time** to browse every retained entry, including older pins, and type to narrow the list.
- Choose **On date** and use the calendar to see a particular day. Search and numbered paste both use that view.
- The time filter only changes what you see. **Clear all** removes all unpinned clips, including hidden ones.

## Picker shortcuts

| In the picker | What happens |
| --- | --- |
| Type | Search copied text, words in pictures or clip types. Try `image` to find pictures. |
| Up, Down, mouse wheel, Page Up, Page Down | Move through the matches. Ctrl+Home and Ctrl+End jump to the ends. |
| Drag the Clipboard header | Move the picker. It remembers the position on that monitor until the script restarts or you move it again. |
| Copy | Close the picker and put that clip on the clipboard, including pictures and formatting. Press Ctrl+V wherever you want to paste it. |
| Click a preview or press Enter | Put it back on the clipboard and send Ctrl+V to the original window. |
| Ctrl+O | Read the selected picture and paste its text. |
| Ctrl+Enter | Paste only the text, when available. |
| Ctrl+B, then 1–9 | Combine the newest matching text clips, oldest first. Esc cancels the count selection. |
| Pin, Unpin or Ctrl+P | Save or unsave that clip. Ctrl+P acts on the blue row. |
| Delete button or Delete key | Remove the clip and any saved pin. The key acts on the blue row. |
| Ctrl+Shift+Delete or Clear all | Remove all unpinned clips, including ones hidden by a search. |
| Esc, Win+V or clicking away | Close without pasting. |

**Pictures and formatting.** Copies can contain Unicode text, HTML, RTF, bitmaps and PNGs.

Copy the actual picture or use a screenshot tool. Copying a file in Explorer gives a file list,
which the script skips. Common 24-bit and 32-bit bitmaps get thumbnails. PNGs retain the
original bytes and get a bitmap fallback when the decoded image fits. Paste uses the original
data regardless of thumbnail size. An exact repeat moves to the top.

**Storage and privacy.** History starts when the script starts. It stays in memory, except for
pins, and is cleared when you choose Exit, sign out or shut down. When the script restarts itself (an update, **Apply** in the
shortcut editor, **Choose scripts** or the tray's Reload), it hands the unpinned clips to the new copy in
`%LOCALAPPDATA%\ahk-gordon\clipboard-restart.dat`, encrypted like the pins. The new copy deletes that file as soon as
it has read it. Saving stops after about a second, so on a slow PC with many large pictures the oldest clips can be left out. Pins are encrypted with Windows DPAPI for the current user under
`%LOCALAPPDATA%\ahk-gordon\pins`. The filename includes the UTC copy time and a sequence
number so clips copied in the same second stay in order. Older versions recorded the time
you pinned each clip. Unpinning removes the saved file. Clearing this list leaves the current system clipboard alone. The script has no sync or network calls. It skips
copies marked private with [Windows' clipboard exclusion flags](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats)
and marks its own pastes for exclusion. Other copies can include passwords. Use **Pause clipboard
history** in the tray before copying sensitive data. Windows' own history and cross-device sync
run independently if enabled. Check those settings separately on a work PC.

**Extending it.** The defaults are 500 items, 4 MiB per text clip, 48 MiB per picture clip and
160 MiB of clipboard data in total. The oldest unpinned items go first. If pins fill the history,
unpin or delete one to make room. Change `RecentHours` or the limits in `hotkeys.ahk` or at the top of the
standalone class. In the single file, `ClipboardClip.Read` chooses formats, `ClipboardHistory.Remember`
orders the list, and `Build` and `Action` define the controls and their behavior.
