# Choose your shortcuts

[All shortcuts](../README.md) · [Download the ZIP](https://github.com/DanielGGordon/ahk-gordon/archive/refs/heads/main.zip)

1. Install [AutoHotkey v2](https://www.autohotkey.com/). Extract the whole ZIP and double-click **Install.ahk**.
2. Check as many features as you like. For screenshots you can search and paste as text, select both **ScreenSnappy screenshots** and **Clipboard history and image text**. Either works alone.
3. Optionally check **Start my shortcuts when I sign in**. Choose **Install and run**. You can delete the ZIP and extracted folder once the shortcuts start.

![Choose your shortcuts with four features selected](screenshots/install.png)

*Start with just the shortcuts you need. Selecting clipboard history takes over Win+V. Selecting ScreenSnappy takes over Print Screen, Alt+Print Screen and Win+Shift+S.*

## Change your mind

Right-click the green AutoHotkey tray icon and choose **Choose scripts**, or search the Start menu for **Choose scripts**. Check or uncheck features and select **Apply changes**. This restarts your shortcuts and clears unpinned clipboard history. Pin important items first. To start again after exiting, search for **Run shortcuts**.

- Select **Shortcut editor** to change the enabled bindings in `hotkeys.ahk`. The installer shows factory shortcuts. Changes you make in the editor survive removing and adding a feature again.
- **Pause Chrome** and **Unzip Latest Download** are available from the tray when selected, even without a keyboard that can send F13 or F14.
- Saved arrangements can store active Chrome and Firefox URLs in a local file. See [browser privacy](../scripts/windows/arrangements.md#chrome-and-firefox).
- Win+V has its own [privacy and storage settings](clipboard.md). [ScreenSnappy](../scripts/capture/README.md) keeps a separate local folder of up to 100 PNGs. Turn off startup in any older standalone copies and exit them to avoid duplicate shortcuts.

## Updates and files

To update, extract a new ZIP and run its **Install.ahk**. Your previous selections appear automatically. There is no Git or network requirement for the installer.

The installer copies the available scripts into `%LOCALAPPDATA%\ahk-gordon\shortcuts`, validates your selection and builds a personal `main.ahk`. It loads the selected features and their shared libraries. Unchecked features register no hotkeys. `selection.ini` stores the choices and `hotkeys.ahk` holds enabled settings. Use **Choose scripts** to change the list because the installer regenerates `main.ahk`.

The [repository entry point](../main.ahk) runs the full set directly from a Git checkout, including the [Git updater](scripts.md#update-from-github). Exit it before using the installer.

## Remove the installation

1. Uncheck **Start my shortcuts when I sign in** and apply. Right-click the tray icon and choose **Exit**.
2. Open `shell:programs` and delete the `ahk-gordon` shortcut folder.
3. Back up any saved arrangements or customizations you want. Delete `%LOCALAPPDATA%\ahk-gordon\shortcuts`.
4. If you also want to erase stored pictures and pins, delete `%TEMP%\ScreenSnappy` and `%LOCALAPPDATA%\ahk-gordon\pins`. Standalone copies use those folders too.
