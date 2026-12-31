<img src="assets/icon.svg" width="64" height="64" alt="">

# ahk-gordon

Windows shortcuts for clipboard history, window layouts and everyday tasks. Everything runs in [AutoHotkey v2](https://www.autohotkey.com/).

## Get started

1. Install [AutoHotkey v2](https://www.autohotkey.com/), [download the ZIP](https://github.com/DanielGGordon/ahk-gordon/archive/refs/heads/main.zip) and choose **Extract All**.
2. Double-click [Install.ahk](Install.ahk). Check the features you want and choose **Install and run**.
3. Right-click the tray icon for **Choose scripts** or **Check for updates**. Neither requires Git.

| Choose your shortcuts | Update without Git |
| --- | --- |
| ![Installer with clipboard history, ScreenSnappy, the layout picker and shortcut editor checked](docs/screenshots/install.png) | ![Update confirmation showing Not now and Install update](docs/screenshots/update.png) |
| Pick the features you want. You can also start them at sign-in. | A tray notification lets you know when an update is available at startup. Choose **Check for updates** to review it, then **Install update** to restart. |

[Installation, updates and removal](docs/install.md)

For the full Git checkout, run [main.ahk](main.ahk) directly. For a single script, save [clipboard history](https://raw.githubusercontent.com/DanielGGordon/ahk-gordon/main/lib/clipboard-history.ahk) or [ScreenSnappy](https://raw.githubusercontent.com/DanielGGordon/ahk-gordon/main/scripts/capture/ScreenSnappy.ahk). Run one copy of each feature.

## Shortcuts

| Default keys | Action |
| --- | --- |
| Win+V | [Search and paste recent text and pictures](#clipboard-history) |
| PrtSc or Win+Shift+S | [Capture and annotate the screen](scripts/capture/README.md) |
| Ctrl+Win+Alt+Space | [Pick a window layout](scripts/windows/README.md#layout-picker) |
| Ctrl+Win+Alt+Arrow | [Snap the active window to half the screen](scripts/windows/README.md#snap-one-window) |
| Ctrl+Win+Alt+1 through 6 | [Arrange recent windows](scripts/windows/README.md#arrange-several-windows) and press again to rotate them |
| Ctrl+Win+Alt+F5 / F6 / F7 | [Save windows and Chrome or Firefox URLs](scripts/windows/arrangements.md#chrome-and-firefox) in slot 1, 2 or 3 |
| Ctrl+Win+Alt+F1 / F2 / F3 | [Restore an arrangement](scripts/windows/arrangements.md) and reopen missing pages |
| Ctrl+Win+Alt+S | [Edit shortcuts](scripts/shortcuts/README.md) |
| Ctrl+Shift+Win+F13 | [Pause Chrome](scripts/PauseChrome.ahk) from any window |
| Ctrl+Shift+Win+F14 | [Unzip the latest download](scripts/UnzipLatestDownload.ahk) into the open Explorer folder |
| Ctrl+Shift+F24 | [Update from GitHub](docs/scripts.md#update-from-github) and restart (Git checkout only) |

## Clipboard history

Press **Win+V** and drag the header to move the picker. Click a preview or press **Enter** to paste now. Choose **Copy** to paste later with **Ctrl+V**. **Ctrl+Enter** pastes plain text.

| Browse recent copies | Find and pin a picture | Paste several lines |
| --- | --- | --- |
| ![Win+V showing text and pictures with Copy, Pin and Delete buttons on each row](docs/screenshots/clipboard-1-history.png) | ![Clipboard filtered to images with one picture pinned](docs/screenshots/clipboard-2-images.png) | ![Ctrl+B opens the numbered paste choices](docs/screenshots/clipboard-3-batch.png) |
| Start with the last 12 hours or show older clips. Select a thumbnail to paste the full picture. | Type `image` to filter. **Ctrl+P** pins the selection across restarts. | Press **Ctrl+B**, then **3** to paste the newest three matching text clips, oldest first, one per line. |

History stays local. Pins are saved to disk, encrypted. Other clips are kept through updates and restarts of the script, and cleared when you exit it or sign out. Windows clipboard history and sync have separate settings.
[Clipboard shortcuts, limits and privacy](docs/clipboard.md)

## Capture a screenshot and copy its text

| [ScreenSnappy](scripts/capture/README.md) | [Read text from a picture](docs/clipboard.md#read-text-from-pictures) |
| --- | --- |
| ![ScreenSnappy editor with a red arrow and a black box hiding a computer name](docs/screenshots/screensnappy-editor.png) | ![Win+V finds a picture of a conference schedule by the word workshop](docs/screenshots/clipboard-4-ocr.png) |
| **PrtSc** lets you drag a region or click a window. Draw an arrow or press **B** to cover details. **Esc** finishes editing. | Press **Win+V** and search for words in a screenshot. **Ctrl+O** pastes the words. **Enter** pastes the picture. |

Windows reads pictures locally. ScreenSnappy separately keeps up to 100 PNGs in `%TEMP%\ScreenSnappy`.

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
