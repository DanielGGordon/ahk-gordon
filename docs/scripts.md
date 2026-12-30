# Script keys and updates

[← All shortcuts](../README.md)

| Default shortcut | What it does |
| --- | --- |
| Ctrl+Shift+Win+F13 | [Pause Chrome](../scripts/PauseChrome.ahk) pauses the playing tab without switching windows. |
| Ctrl+Shift+Win+F14 | [Unzip Latest Download](../scripts/UnzipLatestDownload.ahk) extracts the newest ZIP in Downloads into the active Explorer folder or the desktop. |
| Ctrl+Shift+F24 | [Update](../scripts/Update.ahk) fetches the latest scripts and restarts AutoHotkey. |

## How script keys work

Besides the snapping, `main.ahk` runs small scripts, one per file in `scripts\`, each bound to a chord that a
key of Dan's QMK keyboards sends (Ctrl+Shift+Win+F13 and the like). Most are written by Keymap Studio's AHK
forge: Dan describes a script in the Studio ("pause whatever is playing in Chrome"), an AI writes it and a test
for it, the test runs on the Windows test VM, and the forge merges it into `main` and puts its chord on the key
Dan chose. The convention, the exact file formats and the test contract are in
[`scripts/README.md`](../scripts/README.md).

- `scripts\<Name>.ahk`: one function `Script_<Name>`, with four header lines (label, description, request, test
  level) that the Studio shows.
- `script-keys.ahk`: one `#Include` line and one table row (`["^+#F13", Script_PauseChrome],`) per script;
  `main.ahk` includes it last. Each row is bound on its own (`scripts\shortcuts\script-keyboard.ahk`): a row whose chord
  `hotkeys.ahk` or `keyboard-keys.ahk` already uses, or that is wrong, is skipped and named in a tooltip at
  start, and the other rows still work. An error inside a script shows as a tray notification ("PauseChrome
  failed: ..."), never as AutoHotkey's error box.
- The 35 window-snap rows of `keyboard-keys.ahk` are not touched by any of this.

## Update from GitHub

Installed from a ZIP? Use [Check for updates](install.md#update-without-git) in the tray. The steps below apply to a Git checkout.

**The Update key: Ctrl+Shift+F24** (also the tray item "Update from GitHub"; in the Studio "Update AHK
scripts"). Nothing new reaches this PC until it is pressed: there is no check at start and no timer. It
(`lib\update.ahk`):

1. runs git hidden (`C:\Program Files\Git\cmd\git.exe`, else `git.exe` on PATH), in this folder, which must be
   a clone of ahk-gordon on `main`;
2. `git fetch origin main` (60 s at most); already there: "Already up to date (9f2a1b0)." and nothing else;
3. fast-forwards only: uncommitted edits to files the update does not touch stay (an Apply of the shortcut
   editor changes `hotkeys.ahk`, which forge scripts never touch); an edit to a file the update changes, or
   commits of this clone's own, refuse the update and nothing changes. Never a stash, never `reset --hard`;
4. has AutoHotkey check the new version (`/Validate` of `main.ahk`, 30 s; a load-time warning counts as an
   error); refused: `git reset --keep` back to the old commit, "The new version does not load (...), so the
   update was undone. Still on <old>.";
5. writes `update.last` (git-ignored: the old and new commit and the new commits' subjects) and restarts the
   script (`Reload()`, the same AutoHotkey executable, so UI Access is kept);
6. the new version, 3 s after a clean start, deletes `update.last` and shows "Updated to <sha>" with the
   subjects ("Add script: Pause Chrome"). If instead it does not load, or throws or exits while it starts, the
   update is undone the same way (`git reset --keep`) and the old version restarts and says so; this is the
   shortcut editor's restart safety applied to the update. If the undo itself fails (a locked file), a message
   box says so and gives the exact `git reset --keep` command to run by hand.

Failures are a message box (title "AHK update", closes itself after 60 s): Git for Windows missing, not a clone
on `main`, GitHub not reachable, local changes in the way, commits of the clone's own, the new version not
loading. The PC's clone must be able to `git pull` without a prompt (Git Credential Manager signed in).
**The first time**, this key does not exist yet on a PC: pull once by hand (`git pull` in this folder, then
Reload from the tray menu).
