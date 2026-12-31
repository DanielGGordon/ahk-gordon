# Choose your shortcuts

[All shortcuts](../README.md) · [Download the ZIP](https://github.com/DanielGGordon/ahk-gordon/archive/refs/heads/main.zip)

1. Install [AutoHotkey v2](https://www.autohotkey.com/). Extract the whole ZIP and double-click **Install.ahk**.
2. Check as many features as you like. For screenshots you can search and paste as text, select both **ScreenSnappy screenshots** and **Clipboard history and image text**. Either works alone.
3. Optionally check **Start my shortcuts when I sign in**. Choose **Install and run**. You can delete the ZIP and extracted folder once the shortcuts start.

![Choose your shortcuts with four features selected](screenshots/install.png)

*Features start unchecked. Startup update checks are on by default. Selecting clipboard history takes over Win+V. Selecting ScreenSnappy takes over Print Screen, Alt+Print Screen and Win+Shift+S.*

## Change your mind

Right-click the green AutoHotkey tray icon and choose **Choose scripts**, or search the Start menu for **Choose scripts**. Check or uncheck features and select **Apply changes**. This restarts your shortcuts and keeps your clipboard history, unless you uncheck it. To start again after exiting, search for **Run shortcuts**.

- Select **Shortcut editor** to change the enabled bindings in `hotkeys.ahk`. The installer shows factory shortcuts. Changes you make in the editor survive removing and adding a feature again.
- **Pause Chrome** and **Unzip Latest Download** are available from the tray when selected, even without a keyboard that can send F13 or F14.
- Saved arrangements can store active Chrome and Firefox URLs in a local file. See [browser privacy](../scripts/windows/arrangements.md#chrome-and-firefox).
- Win+V has its own [privacy and storage settings](clipboard.md). [ScreenSnappy](../scripts/capture/README.md) keeps a separate local folder of up to 100 PNGs. Turn off startup in any older standalone copies and exit them to avoid duplicate shortcuts.

## Update without Git

Each time your installed shortcuts start, they check GitHub once in the background. If an update is available, Windows shows a notification and the tray icon's tooltip says **Update available**. Your shortcuts keep running until you approve an update. If you're offline or already up to date, the check stays quiet.

To turn off these checks, open **Choose scripts**, clear **Check GitHub for updates at startup** and apply. You can still check manually.

To review an update or check anytime, right-click the green ahk-gordon icon by the clock and choose **Check for updates**. If the icon is hidden, look under **^** or open **Run shortcuts** from Start. Close **Choose scripts** before checking.

![Update prompt offering to keep the current version or install the latest scripts](screenshots/update.png)

Choose **Install update** to restart with the latest scripts. **Not now** keeps your current session running. Your clipboard history carries over. If the prompt asks you to pin items first, you have an older version that still clears unpinned clips.

- The checker uses Windows' curl and tar to compare the public GitHub `main` ZIP with the installed files. After a match, startup checks send GitHub the ZIP's version tag so an unchanged archive can be skipped. Manual checks always fetch a fresh ZIP. No account or Git installation is required. Clipboard contents and settings stay on your PC.
- Enabled features, shortcut editor changes, saved layouts, clipboard history, pins and your sign-in choice carry over. New features start unchecked. Use **Choose scripts** to add them. Back up any direct edits to files in `lib` or `scripts` because updates replace those files.
- The installer validates the new configuration before stopping the current one. It keeps the previous copy until the new main script finishes starting. If a selected feature disappears, use the manual installer to review your choices.

**Missing the menu item?** For an older installation, [download a fresh ZIP](https://github.com/DanielGGordon/ahk-gordon/archive/refs/heads/main.zip), extract it, run **Install.ahk** and select **Apply changes** once. The same method works if your PC blocks the download tools. For a standalone script, replace that file manually or use the installer and select only that feature.

## Installed files

The installer copies the available scripts into `%LOCALAPPDATA%\ahk-gordon\shortcuts`, validates your selection and builds a personal `main.ahk`. It loads the selected features and their shared libraries. Unchecked features register no hotkeys. `selection.ini` stores the choices and `hotkeys.ahk` holds enabled settings. Use **Choose scripts** to change the list because the installer regenerates `main.ahk`.

The [repository entry point](../main.ahk) runs the full set directly from a Git checkout, including the [Git updater](scripts.md#update-from-github). Exit it before using the installer.

## Remove the installation

1. Uncheck **Start my shortcuts when I sign in** and apply. Right-click the tray icon and choose **Exit**.
2. Open `shell:programs` and delete the `ahk-gordon` shortcut folder.
3. Back up any saved arrangements or customizations you want. Delete `%LOCALAPPDATA%\ahk-gordon\shortcuts`.
4. If you also want to erase stored pictures and pins, delete `%TEMP%\ScreenSnappy`, `%LOCALAPPDATA%\ahk-gordon\pins` and, if it is there, `%LOCALAPPDATA%\ahk-gordon\clipboard-restart.dat`. Standalone copies use those too.
