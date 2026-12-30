<img src="assets/icon.svg" width="64" height="64" alt="">

# ahk-gordon

Windows shortcuts for clipboard history, window layouts and everyday tasks. Everything runs in [AutoHotkey v2](https://www.autohotkey.com/).

## Get started

1. Install AutoHotkey v2 and [clone this repository](https://github.com/DanielGGordon/ahk-gordon).
2. Double-click [main.ahk](main.ahk). To run it at sign-in, put a shortcut to it in `shell:startup`.
3. Copy something and press **Win+V**, or press **Ctrl+Win+Alt+Space** to place a window.

For **clipboard history alone**, [save this single script](https://raw.githubusercontent.com/DanielGGordon/ahk-gordon/main/lib/clipboard-history.ahk) and double-click it. Run either the standalone script or `main.ahk`.

## Shortcuts

| Default keys | Action |
| --- | --- |
| Win+V | [Search and paste recent text and pictures](#clipboard-history) |
| Ctrl+Win+Alt+Space | [Pick a window layout](scripts/windows/README.md#layout-picker) |
| Ctrl+Win+Alt+Arrow | [Snap the active window to half the screen](scripts/windows/README.md#snap-one-window) |
| Ctrl+Win+Alt+1 through 6 | [Arrange recent windows](scripts/windows/README.md#arrange-several-windows) and press again to rotate them |
| Ctrl+Win+Alt+F5 / F6 / F7 | [Save windows and Chrome or Firefox URLs](scripts/windows/arrangements.md#chrome-and-firefox) in slot 1, 2 or 3 |
| Ctrl+Win+Alt+F1 / F2 / F3 | [Restore an arrangement](scripts/windows/arrangements.md) and reopen missing pages |
| Ctrl+Win+Alt+S | [Edit shortcuts](scripts/shortcuts/README.md) |
| Ctrl+Shift+Win+F13 | [Pause Chrome](scripts/PauseChrome.ahk) from any window |
| Ctrl+Shift+Win+F14 | [Unzip the latest download](scripts/UnzipLatestDownload.ahk) into the open Explorer folder |
| Ctrl+Shift+F24 | [Update from GitHub](docs/scripts.md#update-from-github) and restart |

## Clipboard history

Press **Win+V** where you want to paste. Click a clip or use **↑ / ↓** and **Enter**. **Ctrl+Enter** pastes plain text.

| Browse recent copies | Find and pin a picture | Paste several lines |
| --- | --- | --- |
| ![Win+V showing timestamps, text and picture thumbnails](docs/screenshots/clipboard-1-history.png) | ![Clipboard filtered to images with one picture pinned](docs/screenshots/clipboard-2-images.png) | ![Ctrl+B opens the numbered paste choices](docs/screenshots/clipboard-3-batch.png) |
| Start with the last 12 hours or show older clips. Select a thumbnail to paste the full picture. | Type `image` to filter. **Ctrl+P** pins the selection across restarts. | Press **Ctrl+B**, then **3** to paste the newest three matching text clips, oldest first, one per line. |

History stays local. Only pins are saved to disk. Windows clipboard history and sync have separate settings.
[Clipboard shortcuts, limits and privacy](docs/clipboard.md)

## Window layouts and shortcut editor

| [Place a window](scripts/windows/README.md) | [Change a shortcut](scripts/shortcuts/README.md) |
| --- | --- |
| ![Layout picker with the left two-thirds selected](docs/screenshots/picker-1-layouts.png) | ![Shortcut editor listing actions and their keys](docs/screenshots/shortcuts-1-list.png) |
| **Ctrl+Win+Alt+Space** opens the picker. The footer shows the key for the highlighted tile. | **Ctrl+Win+Alt+S** opens the editor. Select an action, press the new keys, then choose **Apply**. |

[See a saved desktop restored step by step](scripts/windows/arrangements.md) · [All QMK window keys](scripts/shortcuts/keyboard.md)

## Customize and test

- [hotkeys.ahk](hotkeys.ahk) holds shortcuts and settings. [keyboard-keys.ahk](keyboard-keys.ahk) and [script-keys.ahk](script-keys.ahk) map the extra keyboard keys.
- [Add a keyboard script](scripts/README.md) or [use the snapping library in your own script](lib/README.md).
- [Run the Windows tests and capture screenshots](test/running.md) · [Test reference](test/README.md)
