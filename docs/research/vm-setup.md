# The Windows 11 test VM as this project uses it

Inventory taken on 2026-11-11 with `test/inventory.ahk`, `test/display.ahk` and PowerShell over
`winvm ssh`. General VM handling is in `~/.claude/windows-vm.md`; this file holds only what matters
for window-snapping tests. Measurements made on it: [`vm-probe.md`](vm-probe.md).

## What the VM is

| Item | Value |
| --- | --- |
| Windows | Windows 11 Pro 25H2, build 10.0.26200.8037 (`A_OSVersion` = `10.0.26200`) |
| Hypervisor display | QEMU, "Red Hat VirtIO GPU DOD controller" (display-only driver, DWM renders in software) |
| Monitors | 1 |
| Resolution | 1280 x 800 |
| DPI scale | 100% (96 DPI); Windows recommends 100% for this display |
| Work area | `0,0 1280x752` |
| Taskbar | bottom, 48 px high, `0,752 1280x48`, class `Shell_TrayWnd`, topmost tool window, rect = DWM frame |
| Width / height divisibility | work-area width 1280 = 3 x 426 + 2 (not divisible by 3 or 6); height 752 = 3 x 250 + 2 (not divisible by 3), even |
| Theme | light apps, light system, accent colour not shown on borders (`ColorPrevalence` = 0), drop shadows on, window animations on (`MinAnimate` = 1), Snap Assist on |
| UAC | off (`EnableLUA` = 0): every process of user `Docker` is elevated, and `winvm gui` starts things at highest privilege |
| AutoHotkey | v2.0.30, `C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe`; a stock script's thread is **system-DPI aware** (awareness 1), not per-monitor |
| Guest time zone | UTC |

System metrics as AutoHotkey reads them (they do **not** give the invisible border; see vm-probe.md):

| Scale | `SM_CXSIZEFRAME` | `SM_CXPADDEDBORDER` | `SM_CXFIXEDFRAME` | `SM_CYCAPTION` | `SM_CXMINTRACK` x `SM_CYMINTRACK` | taskbar height | work area at 1920x1080 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 100% | 4 | 4 | 3 | 23 | 136 x 39 | 48 | 1920x1032 |
| 125% | 4 | 5 | 3 | 29 | 166 x 47 | 60 | 1920x1020 |
| 150% | 5 | 6 | 3 | 34 | 198 x 56 | 72 | 1920x1008 |

## Apps on the VM

Present before this run and used as test windows:

| App | Version | Kind name in `test/apps.ahk` |
| --- | --- | --- |
| Font Viewer (`fontview.exe`), Registry Editor, Character Map | Windows 26200 | `win32`, `regedit`, `charmap` |
| Windows 11 Notepad (Store package) | 11.2501.31.0 | `notepad` |
| File Explorer | Windows 26200 | `explorer` |
| Console host (`conhost.exe cmd.exe`) | Windows 26200 | `conhost` |
| Windows Terminal | 1.18.10301.0 | `terminal` |
| Microsoft Edge | 157.0.4341.46 (`msedge.exe` at test time; it updates itself) | `edge` |
| Calculator (UWP in `ApplicationFrameHost`) | 11.2502.2.0 | `calc` |
| Settings (UWP in `ApplicationFrameHost`) | Windows 26200 | `settings` |
| Paint (Store package) | 11.2412.295.0 | `paint` |
| Task Manager | Windows 26200 | `taskmgr` |
| AutoHotkey Gui windows and the AutoHotkey main window | 2.0.30 | `gui-*`, `ahk-main` |

Also installed but not used: Microsoft Store, Photos, Clipchamp, new Outlook, Teams, To Do, VB-CABLE.
Not installed: Chrome, Firefox, Office, any Qt or Java app. Those kinds are **not measured**.

## What this run added or changed on the VM

| Change | Where | Undo |
| --- | --- | --- |
| **VS Code 1.146.0**, portable zip (the Electron test app). Not registered with Windows, no installer run. sha256 of the zip `0d47f5bbff72499c6a4a92f6d72dd8cc5ba4606185f624465032626614119d61`, from `update.code.visualstudio.com` (win32-x64-archive, stable). | `C:\ahk-gordon\apps\vscode\` (about 1.1 GB with its `data` folder) | `winvm ssh 'Remove-Item -Recurse -Force C:\ahk-gordon\apps'` |
| Test scripts, window registry, private Edge profile, screenshots | `C:\ahk-gordon\test`, `\run`, `\out` | `winvm ssh 'Remove-Item -Recurse -Force C:\ahk-gordon'` |
| **DWM effects forced on**: `HKLM\SOFTWARE\Microsoft\Windows\Dwm\ForceEffectMode` = 2 (DWORD), then DWM restarted. **Left on.** | registry, machine-wide | see below |

The build stage (same day, the library and `test/snap-test.ahk`) installed nothing and changed no
system setting. It adds `C:\ahk-gordon\main.ahk`, `hotkeys.ahk` and `lib\` next to the test scripts
(`test/vm.sh sync`), writes its logs and screenshots to `C:\ahk-gordon\out` (emptied by `test/vm.sh
pullout`), and `test/run-all.sh` switches the resolution and scale and docks temporary app bars, all
put back at the end (1280x800, 100%, no bars, test windows closed, no AutoHotkey process left).

The design stage (same day, `test/proto.ahk`) installed nothing and changed no setting. It switched to
1920x1080 at 150% for two runs and docked temporary app bars for two others; all of that is undone.

Resolution, DPI scale, wallpaper and desktop icons were changed during the run and are back at
1280x800, 100%, the stock wallpaper, icons visible. All test windows are closed and no AutoHotkey
process is running.

### Rounded corners: `ForceEffectMode`

Out of the box this VM drew every window with **square** corners: DWM renders in software here and
then skips the Windows 11 corner rounding. A real Windows 11 PC rounds them, and rounded corners are
exactly where the desktop shows through between snapped windows. With `ForceEffectMode` = 2 the VM
rounds corners like a real PC (measured: 12 to 14 desktop pixels in each corner of a floating window at
100%, 21 at 125%, 31 at 150%; before the change: 0).

```bash
# turn on (already on)
winvm ssh 'reg add "HKLM\SOFTWARE\Microsoft\Windows\Dwm" /v ForceEffectMode /t REG_DWORD /d 2 /f; Stop-Process -Name dwm -Force'
# turn off again (back to how the VM was installed)
winvm ssh 'reg delete "HKLM\SOFTWARE\Microsoft\Windows\Dwm" /v ForceEffectMode /f; Stop-Process -Name dwm -Force'
```

Killing `dwm.exe` is safe: Windows restarts it within a few seconds and open windows survive. Give it
5 seconds, and re-raise the windows before taking a screenshot (some are not repainted until then).
The value survives a reboot. It was left on because every later snapping test needs real corners;
the insets, frames and move results were identical before and after the change.

## Changing resolution and DPI scale

`test/display.ahk` does both from the desktop session and prints the new work area.

```bash
test/vm.sh run display.ahk modes            # what the driver offers
test/vm.sh run display.ahk set 1360x768     # ChangeDisplaySettingsExW, CDS_UPDATEREGISTRY
test/vm.sh run display.ahk scale 150        # SPI_SETLOGICALDPIOVERRIDE (0x9F), applies at once, no sign-out
test/vm.sh run display.ahk scale 100        # always put both back
test/vm.sh run display.ahk set 1280x800
test/vm.sh run display.ahk status
```

Modes offered: 640x480, 800x600, 1024x768, 1280x720, 1280x768, 1280x800, 1280x960, 1280x1024,
1360x768, 1400x1050, 1440x900, 1600x1200, 1680x1050, 1792x1344, 1856x1392, 1920x1080, 1920x1200,
1920x1440, 2048x1152, 2560x1080, 3840x2160, 4096x2160, 5120x2160.

| Mode at 100% | Work area | width mod 3 | width mod 6 | height mod 3 |
| --- | --- | --- | --- | --- |
| 1280x800 (default) | 1280x752 | 2 | 2 | 2 |
| 1360x768 | 1360x720 | 1 | 4 | 0 |
| 1400x1050 (not tried) | 1400x1002 | 2 | 2 | 0 |
| 1920x1080 | 1920x1032 | 0 | 0 | 0 |

No offered mode has an odd width, and no combination tried gave an odd work-area height, so "a half
that does not divide" was **not measured**.

Scale facts measured here:

- The scale change is live. Per-monitor-aware apps (Explorer, Notepad, Edge, VS Code, Terminal,
  Calculator) get `WM_DPICHANGED` and resize themselves. Windows of system-aware processes that were
  already running (AutoHotkey Guis, Font Viewer) stay at window DPI 96 and are bitmap-stretched.
- A process started **after** the change gets the new system DPI without signing out (a fresh
  AutoHotkey reported `A_ScreenDPI` 120 and 144).
- After a scale change close and reopen the test windows (`apps.ahk close`, `apps.ahk open`) unless
  the stretched state is what you want to measure.
- Use 1920x1080 for 125% and 150%: at 1280x800 the logical desktop gets too small for the apps'
  minimum sizes.

## Driving it

- One `winvm gui` call costs about 7 seconds before the command starts. `test/vm.sh run` adds a file
  sync. Batch work inside one AutoHotkey script instead of many calls.
- `winvm screenshot` was used at 1280x800, 100% only (full 1280x800 PNG, pixels identical in meaning
  to the in-script grabs). At other resolutions and scales it was **not tried**. `SaveScreenPng()` in
  `test/lib/winprobe.ahk` writes the screen from inside a script, at the instant the script chooses,
  and returned full physical-pixel images at 1360x768 and at 1920x1080 with 125% and 150%.
- Scripts run elevated. Launching through the shell does not drop the elevation here (UAC is off), so
  **a non-elevated script against elevated or non-elevated windows was not measured**.
- Usage of the test scripts: [`test/README.md`](../../test/README.md).
