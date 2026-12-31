# Windows test reference

[All shortcuts](../README.md) · [Run tests and capture screenshots](running.md)

Scripts that open real windows on the Windows 11 VM and measure where their visible frames are, and the
test harness of the snapping library `lib/snap.ahk`.

## Test the snapping library

```bash
winvm up
test/run-all.sh                                   # everything, every display; exit 1 on any failure
test/run-all.sh D1 D2                             # chosen displays only
TIMEOUT=900 test/vm.sh run snap-test.ahk 8 display=D1      # one scenario (ids: docs/design.md section 11)
TIMEOUT=900 test/vm.sh run snap-test.ahk all display=D1    # every scenario planned for the current display
test/vm.sh main && test/vm.sh run snap-keys.ahk explorer   # the real hotkeys, timed from another process
test/vm.sh main && TIMEOUT=600 test/vm.sh run split-keys.ahk all tag=D1   # the multi-window layouts (Ctrl+Win+Alt+1..6)
```

Displays: D1 1280x800 at 100% (work area 1280x752), D2 1360x768 (1360x720), D3 1920x1080 at 125%,
D4 1920x1080 at 150%, D5 1280x800 with docked bars `appbar.ahk left 61 top 41` (1219x711 at 61,41).
`snap-test.ahk` does not change the display; `run-all.sh` does, and puts it back to D1 at the end.

What a tiling scenario does, per layout step: opens the kinds it needs (apps.ahk), puts every window
somewhere floating, snaps each through the library (`Snap.Layout(name, hwnd)`, timed with
QueryPerformanceCounter), then raises the windows over the loud backdrop and measures:

- **per window**: status, frame error per side against the expected cell (computed by the harness
  with its own formula), library time `ms` and harness time `callMs` (fail at 400 ms or more);
- **per shared edge and per work-area edge** (`edges`): the distance between the two visible frames
  (or frame and work-area edge), `0px`, `gap N px` or `overlap N px`, and the number of desktop
  pixels found next to that edge;
- **the whole work area**: gap pixels and corner pixels by the two-backdrop method below, overlap
  pixels from the frames, and any frame that changed after the snap returned (`lateChanges`);
- **seams**: the 4 pixels across the middle of every shared edge, over magenta (`m`) and green (`g`);
- screenshots `C:\ahk-gordon\out\<display>-s<id>-<step>.png` (magenta) and `-green.png`, pulled to
  `test/artifacts/run-<stamp>/<display>/` by run-all.sh.

**What a seam looks like.** A floating Windows 11 window's outermost frame pixel is a translucent
border (about half opaque at 100%). Two snapped windows therefore show a 2 px line between them that
is tinted by whatever is behind (green-tinted `2FA62F` over the green backdrop, magenta-tinted over
magenta, wallpaper-tinted on a real desktop). Those 2 pixels are the two windows' own border pixels,
inside both DWM frames: the left window's last column and the right window's first. A gap pixel is
pure backdrop (`FF00FF` / `00FF00`, or a shadow-darkened shade with red = blue or red = blue = 0).
Scenario 30 sets `Snap.BorderColor := 0x757575` and checks that the same seam pixels then read the same
over both backdrops; `snap-test.ahk <id> show=1 border=757575` shows it on screen.

Show mode, for screenshots by a person or another agent: `test/vm.sh bg snap-test.ahk <id> show=<step>
[backdrop|backdrop=green] [border=RRGGBB]` runs a tiling scenario up to that step, leaves the windows
snapped and keeps the process alive (so the corners stay square) until `test/vm.sh run snap-test.ahk
stop`. Steps per scenario: 4 (halves) 4, 5 (column thirds) 4, 6 (two-thirds) 4, 7 (quarters) 3,
8 (sixths) 2, 9 (row thirds) 4, 10 (mixed grids) 2, 29 (25/50/25) 4, 30 (sixths, opaque border) 1,
12 (sixths, round corners) 1, 15 (sixths with minimum sizes) 1, 16 (same, forced) 1, 23 (2 x 2 with a
virtualized window) 1, 31 (row thirds with Calculator, then Paint, too tall for the middle third) 2,
33 (the unaware window tiled with others) 1 to 13, 35 (bitmap-shrunk windows tiled with others, on a display
prepared as run-all.sh does) 1 to 8.
Each step's windows are listed in the scenario's function in `snap-test.ahk`.

**Desktop inside a frame (fix round 2).** A frame check cannot see a window that leaves part of its own
frame transparent: the verifier found a 1 px desktop column inside the right border of a bitmap-stretched
window at 150% while every frame was on its cell (docs/design.md section 8). The gap count of a tiled
layout does catch it (scenario 33c shows 951 gap pixels per layout with the library's line rule switched
off; no earlier scenario tiled that window in a third), and scenario 22 now also reads the 5 pixels
inside every edge of each virtualized window over both backdrops (`EdgeHoles`).

**Bitmap-shrunk windows (fix round 3).** A system-aware window whose DPI is above its monitor's (opened at
150%, then the scale lowered to 125%) is drawn up to 1 px inside its DWM frame on the left, right and
bottom; the round-3 verifier found the 1 px desktop lines this left along such windows while every frame
was on its cell, and no scenario had ever tiled a window in that state. Scenario 35 does (run-all.sh opens
Font Viewer and the Gui kinds at 150% / 125%, lowers the scale to 125% / 100% at D3 / D2, then runs
`35c,35`; it also snaps two of them from maximized, minimized and arranged): gap pixels over the whole work area, `EdgeHoles` on each shrunk window's visible frame, and the
`approx` rule for shrunk windows written out in `ApproxHolds` (work-area edges never short; past them by
1 or 2 px only off screen, `OffScreenBeyond`). 35c switches the library's model off and must count gap
pixels, so the test is shown to see the lines. `shrinkprobe.ahk` measures where such a window paints.
The late-change check compares the DWM frame read right after each snap with the one read at measuring
time (the library's own `frame` is the painted one for these windows).

Windows that cannot take their cell (`size-limit`, `fixed-size`) are checked against the anchor rule of
docs/design.md section 5, written out again in `CheckGuarantee` (snap-test.ahk) and `Anchored`
(snap-keys.ahk), and independently against the work area: a frame that fits the work area must not
cross any of its four edges. Before fix round 1 both checks looked at the left and top work-area edges
only, which is how Calculator in the middle third running under the taskbar got through. `approx`
results are checked side by side (`ApproxHolds`): inner edges 0 to +2 (2 only where the line of design section 8 was avoided), work-area edges 0 or -1.

Everything here is AutoHotkey v2 plus two host-side helpers. Results and what they mean:
[`docs/research/vm-probe.md`](../docs/research/vm-probe.md). The VM itself:
[`docs/research/vm-setup.md`](../docs/research/vm-setup.md).

## Run something

```bash
winvm up                                   # once; never `winvm down` inside a workflow stage
test/vm.sh run apps.ahk open               # open the standard window set (21 windows, ~25 s)
test/vm.sh run probe.ahk move edge vscode  # one JSON line per window per target on stdout
test/vm.sh run apps.ahk close              # always, when finished
```

`test/vm.sh run <script> [args]` copies `test/*.ahk` and `test/lib/` to `C:\ahk-gordon\test`, runs the
script in the VM's desktop session and prints its stdout. `TIMEOUT=600 test/vm.sh run ...` for long
runs (default 180 s). `test/vm.sh bg <script>` starts a resident script; `test/vm.sh shot <name>`
takes a desktop screenshot into `test/artifacts/` (git-ignored).

## Scripts

| Script | What it does |
| --- | --- |
| `apps.ahk open [kind...\|all]`, `close`, `list`, `kinds` | Opens and closes the test windows. Each window is registered in `C:\ahk-gordon\run\windows.tsv` as `kind<TAB>hwnd<TAB>pid`; every other script finds its targets there by kind, never by title. |
| `probe.ahk <test> [kind...]` | `states`, `move`, `minmax`, `quant`, `lattice`, `settle`, `naive`. See the header of the file. |
| `pixelcheck.ahk [arranged] [kind...]` | One window at a time over the backdrop: DWM frame against screen pixels on all four sides, rounded-corner pixel count, `DWMWA_WINDOW_CORNER_PREFERENCE` and `DWMWA_BORDER_COLOR` set on the foreign window. |
| `tile.ahk <cols>x<rows> <kind>... [naive] [square] [border=RRGGBB] [name=tag] [hold=N]` | Tiles windows with shared cell edges and counts desktop pixels showing through. The reference gap test. |
| `arranged.ahk [kind...]` | Which calls clear the "arranged" state Windows' own snap leaves on a window. |
| `dpictx.ahk [kind...]` | The two rectangles and a compensated move under each thread DPI awareness context. |
| `inventory.ahk [windows] [raw]` | Resolution, DPI, work area, taskbar, system metrics, optionally every top-level window. |
| `display.ahk status\|modes\|set WxH\|scale N` | Changes the VM's resolution and DPI scale. Put them back afterwards. |
| `backdrop.ahk [green]`, `off` | Resident loud backdrop under the test windows, for `winvm screenshot`. |
| `desktop.ahk loud\|restore` | Solid magenta real desktop without icons, and back. |
| `proto.ahk time\|screen\|force\|appbar\|odd\|hook\|elig\|virt\|resident\|fire [kind...]` | Design-stage prototype of the snap algorithm in [`docs/design.md`](../docs/design.md) (DllCall only, no `WinMove`) and the experiments that settled its open points: elapsed time per snap, when the pixels are on the cell, forced sizes, docked app bars and odd work areas, the move/size hook, the eligibility rule, DPI-virtualized windows, the 25 default hotkeys. Results: `docs/research/data/*-proto-*.jsonl` and section 14 of the design. Not the library. |
| `lib/winprobe.ahk` | Shared helpers: `RectOf`, `FrameOf`, `InsetsOf`, `MoveFrame`, `WaitSettled`, `EnsureRestored`, `ScreenGrab`, `SaveScreenPng`, the backdrop, JSON output. |
| `gapcheck.py magenta.png [green.png] --work L,T,W,H --grid CxR [--frames x.jsonl] [--mark out.png]` | Host side (Python + Pillow): counts gap and corner pixels in screenshots; exit code 1 when a gap pixel exists. |
| `seamsheet.py <dir> <tag> <workW> <workH> <outdir>` | Host side (Python + Pillow): for each `<tag>-split-<case>.png` of `split-keys.ahk`, a contact sheet of 16 x 16 px crops around every seam and work-area edge of the layout (at 1/4, 1/2, 3/4 of its length), enlarged 10x, pure desktop pixels outlined in yellow. `test/seamsheet.py test/artifacts/run-<stamp>/D1 D1 1280 752 test/artifacts/seams`. |
| `snap-test.ahk <ids> [display=Dn]` | The library's test harness (above). |
| `snap-keys.ahk [keys=keyboard] <kind>...` | Presses the 28 default hotkeys at a running `main.ahk` (`test/vm.sh main`) and times frame-on-cell from this separate process. `keys=keyboard`: the 28 single-window chords of `keyboard-keys.ahk` instead (Ctrl+Shift+Alt+F13 ...; its own table, written out from the design). |
| `keytip.ahk [orders...]` | Fix round 2: Ctrl+Win+Alt+Left at a running `main.ahk` as separate key events in every modifier release order; fails if Notepad's toolbar band changes (its access-key badges) 600 ms later, or if Left then Right under one held Ctrl+Win+Alt do not both snap, or if a bare Ctrl+Win+Alt press (no key, Alt released first) shows them afterwards. |
| `virtprobe.ahk <kind> cells\|sweep\|logical\|arranged [...] [corner=N] [border=RRGGBB]` | Fix round 2: where a window's pixels really are against its DWM frame, read off the screen over the backdrop (4 pixels inside and 3 outside each edge). `logical x,w0-w1,y,h0-h1` moves the window in its own logical coordinates over a grid of sizes (pipe the output through `holemap.py` to get the see-through-line tables of design section 8); `cells` snaps it through the library; `arranged` compares Windows' own Win+Left. |
| `shrinkprobe.ahk <kind> phys\|logical\|ylogical <a0-a1> <b0-b1> \| model \| cells [Name,...]` | Fix round 3: a bitmap-shrunk window's painted extent against its DWM frame and rect, read off the screen over the backdrop (`pe` per side, - = desktop inside the frame); `model` compares the library's `_PaintedFrame` with the screen over 40 random rects; `cells` snaps through the library and prints the painted error per cell. Ranges `120-131`, or `-12..-7` for negatives. |
| `dpimetrics.ahk [kind...]` | Fix round 3: window DPI, monitor DPI, `AdjustWindowRectExForDpi` borders at both, sizing-frame metrics and attribute 37 of the registered windows: the inputs of the shrunk-window model. |
| `chord-tap.ahk [presses] [parts]` | The Ctrl+Shift+Alt chords of `keyboard-keys.ahk` tapped the way a QMK keyboard sends them (four reports 0.1 to 4 ms apart, Notepad open, `main.ahk` running): fails if any modifier is still down 150 ms later, if a second snap under one held chord goes wrong, or if Notepad shows its access-key badges |
| `keytip-first.ahk [tag\|control]`, `keytip-first.sh <n> [first]` | Fix round 3: the round-3 key-tip sighting replayed: close and reopen the windows, restart `main.ahk`, then the first Ctrl+Win+Alt+Left on Notepad sent as the verifier's driver sent it (`SendEvent "^#!{Left}"`, SendLevel 1, no key delay), Notepad's toolbar band read 900 ms later. `control` = a lone Alt tap, which must show the badges. Run the loop under `winvm lock` at 1360x768. |
| `keylog.ahk <tag>` | Fix round 3: resident low-level keyboard hook that writes every key event (vk, up/down, injected, extra info, ms) to `C:\ahk-gordon\out\keylog-<tag>.txt` until `C:\ahk-gordon\run\keylog.stop` exists. Start it after `main.ahk`. It slows synthetic senders a little, which by itself hid the key-tip race. |
| `keytip-race.ahk <delayMs>` | Fix round 3: stand-in for `main.ahk` whose Ctrl+Win+Alt+Left / Right wait `delayMs` before calling the library; with `keytip-first.ahk` it shows that the key tips appear exactly when the library's Ctrl pair comes after the sender's Alt release (design section 9). |
| `picker-test.ahk model\|pixels [tag=Dn]\|checkA\|gone\|show=<what> [theme=dark] [backdrop]\|stop` | The layout picker in-process (includes `scripts\windows\snap-picker.ahk`). `model`: P1 to P3 of `docs/picker-design.md` (tile order, every layout reachable once, two rows added at run time, the geometry against the design's table at 96 to 192 DPI). `pixels`: opens the panel on regedit and compares every screen and item state (idle, hover, pressed, keyboard focus, Back), light and dark, pixel for pixel with the picture `lib/pickgeo.ahk` paints, and checks the footer text; the other palette as a control must fail; `auto` follows `AppsUseLightTheme` (put back afterwards). Screenshots `C:\ahk-gordon\out\<tag>-pick-<theme>-<state>.png` (plus `-EXPECTED.png` on a mismatch). `gone`: the target closes before the pick. `gdi` (P28): the script's GDI object count does not grow over 40 DPI changes (a font is deleted only after the DC's own font is selected back), with a control that five undeleted fonts raise it by 5. `pixels` also checks P26: every text of the header (title, target title, Back) stands on one baseline row, measured from the screen. `show=`: keeps the panel on the screen in a state, for screenshots (list of states in the header). |
| `picker-keys.ahk <parts> [kind...]` | The picker through a running `main.ahk` (`test/vm.sh main`), from another process: the real Ctrl+Win+Alt+Space (separate key events, Alt released 90 ms later, as a keyboard does), real clicks and keys. Parts: `pixels`, `tiles` (13 one-click tiles: the thumbnail's solid block read off the screen while hovered, the click, the frame exactly on the cell the block depicts, click to frame time), `grids` (15 two-click picks, Back by button and Backspace, double-click), `keys` (the arrow/Tab/Home/End/Enter/Space/Backspace/Esc sequences and all 28 layouts by keyboard), `close`, `hover`, `redirect` (a snap key with the panel open; Notepad's key tips), `refuse`, `states` (maximized, minimized then restored, Win+Left-arranged target), `timing` (30 openings: key to complete panel on screen), `focus` (P27: the closed panel never keeps the keyboard focus: Win then Esc with the panel open gives the focus back to the target, as the control without the panel does; with every test window minimized after an Esc or an "away" close the panel is not the active window and the picker key opens nothing), `keyboard` (`keyboard-keys.ahk`'s Shift+Alt+F24: one press opens the panel on the target, the next closes it, the target active and not moved), `hold` (Ctrl+Win+Alt+Space and Shift+Alt+F24 held past the auto-repeat delay, 20 repeats: one open and the panel stays open; after the release the next press closes it; the control, the same F24 repeats without F24 physically down, opens and closes it again and again. Keys a program sends are never physically down for AutoHotkey and the VM's own keyboard cannot send F24 or repeat, so the key is marked physically down with `SendInput` and `dwExtraInfo` `0xFFC3D44E`, AutoHotkey's marker for an event its hook counts as physical; the comment above `HoldKey` says more); `all` (everything but `held`, which `hold` replaces). Reads the picker's log (`SNAP_PICKER_LOG`). |
| `split-keys.ahk <parts> [tag=Dn] [keys=1,2,...\|keyboard]` | `keys=keyboard`: each layout pressed with its chord of `keyboard-keys.ahk` (Ctrl+Shift+Alt+F22 ...) instead of Ctrl+Win+Alt+1..6; `held keys=keyboard` holds Ctrl+Shift+F22 and Ctrl+Shift+F23 instead of Ctrl+Win+Alt+3 and 6. The multi-window layouts (`lib\snap-split.ahk`, design section 19) through a running `main.ahk` (`test/vm.sh main`), from another process: the real Ctrl+Win+Alt+1..6 as a keyboard presses them. Parts: `layouts` (each key with its own app mix: decoys activated first, then the chosen windows in a known order; exactly those windows taken, each frame exactly on its place, nothing else moved, focus kept, the taken windows above the rest, nothing new on the screen, the two-backdrop gap count and screenshots; then the same key again, every window on by one place, and a third time for 25 / 50 / 25), `minimized`, `maximized`, `maxall` (six maximized windows: the slow case), `fewer` (three windows, the six-way key), `none` (everything minimized: no move, a tooltip), `picker` (the key with the picker panel open), `ontop` (an always-on-top window `main.ahk` never saw activated is not taken), `ontoprecent` (fix round 1: an always-on-top window used just before the active window is taken second, used before the last two third; the same key again rotates), `refused` (fix round 1: the active window stops answering, `stall.ahk`: it is refused, the next two recent windows fill both places, the focus stays on it; the same key again rotates the two; the hung window is never moved, checked again after it answers; answering and active, the same key takes it in the first place), `held` (fix round 1: three auto-repeat key-downs are one layout; a release and a new press while six maximized windows are being placed are a second, rotating press), `ownedtop` (fix round 1: an always-on-top palette owned by a window the press has to raise is still always on top afterwards), `frameless` (fix round 1: a frameless active window keeps the focus and stays above the placed windows when they are raised over the backdrop), `zorder` (`main.ahk` restarted, a window raised over the active one without activation is taken second); `all`. Time = key-down event to the last window's DWM frame on its final rectangle. Screenshots `C:\ahk-gordon\out\<tag>-split-<case>.png` and `-green.png`. Reads `main.ahk`'s layout log (`SNAP_SPLIT_LOG`). |
| `lib/pickgeo.ahk` | The picker's geometry, order, labels, key hints and palette written out again from `docs/picker-design.md`, and a painter of the expected panel for the pixel comparisons. Shares no code with `scripts\windows\snap-picker.ahk`. |
| `save-test.ahk model\|file\|torect\|taskbar\|all` | The saved arrangements in process (includes `scripts\windows\snap-save.ahk`, `docs/layouts-save-design.md` section 13). `model`: L1 to L3 (title similarity against the design's table, matching over a table of entries and live windows covering every tier, monitor mapping over made-up monitor lists, `MapRect` against the six rows of design section 6.2). `file`: L4 (three arrangements written and read back, Unicode titles, hand edits, no `version`, no file). `torect`: part of L5 (`Snap.ToRect` on eight apps at six rectangles, also past the screen's right edge, from maximized, and from minimized without activation while another window keeps the focus). `taskbar`: part of L7 (four windows of the test given app ids of their own and shown one after the other, so that the taskbar's buttons are in a known order: `Taskbar.Order` must give them in that order, with and without the app resolver, in two input orders; every ordinary window once, under 150 ms) and L11 as a model (`SnapSave._Refill`: a fill that refuses hands its spot on). |
| `save-keys.ahk <parts> [tag=Dn]` | The saved arrangements through a running `main.ahk` (`test/vm.sh main`), from another process: the real Ctrl+Win+Alt+F1..F3 and F5..F7 as a keyboard presses them. Parts: `empty` (L14), `roundtrip` (L8, L9, L9c: eight windows saved, the file checked against the harness's own reading, scrambled, two more windows opened, restored: 0 px frame error, states and restore rectangles, stacking, focus, the two others untouched, every match by handle; the same check against the scrambled frames must fail), `slots` (L15, L20: three arrangements, each restored; a held key restores once), `restart` (L16a), `titles` (L10: handles removed from the file, renamed windows), `fill` (L11, L12: closed apps' spots filled from the taskbar left to right; more spots than candidates), `hung` (L18a: a window of the arrangement stops answering after the save, `stall.ahk`: not moved, also not after it answers again; the others restored), `picker` (L21: F5 and F1 with the picker panel open), `none` (L13), `shots` (L25: the README's four pictures); `all` (everything but `shots`). Time = key-down event to the last change of any watched window's frame or state. Reads `main.ahk`'s log (`SNAP_SAVE_LOG`) and slot file (`SNAP_SAVE_FILE`), and the tooltip's text from `main.ahk`'s tooltip window (`TTM_GETTEXTW`). |
| `taskbar-probe.ahk [tree \| time N]` | Design stage of the saved arrangements (`docs/layouts-save-design.md` section 12): reads the Windows 11 taskbar's buttons left to right through UI Automation (COM only) and prints which windows each button stands for and how it was found (`resolver`, `window-aumid`, `process-aumid`, `path`, `exe-name`), with the time of each part. `tree`: every UIA element under the taskbar. `time N`: N timed reads in one process. Not the library. |
| `clipboard-test.ahk` | Clipboard capture, private copies, limits, duplicate handling, persistence, PNG decoding and plain or formatted paste. |
| `clipboard-restart.ahk` | Runs the history in a second process and checks which exits keep unpinned clips (reload, update, second launch, failed start) and which forget them, that the hand-over file is encrypted and deleted, and how long saving takes. |
| `clipboard-images.ahk` | Copies the standalone script to a temporary folder, supplies a real 1920×1080 bitmap, checks the preview, pins, restarts and verifies two pixels at the paste destination. |
| `clipboard-keys.ahk` | Drives Win+V against a running `main.ahk` with keys and clicks. Run each clipboard test under the desktop lock as shown in [Running the Windows tests](running.md). |
| `editor-test.ahk read\|write\|shapes\|findings\|shortcut\|files\|crosscheck\|all` | The shortcut editor in process (includes `scripts\shortcuts\shortcut-editor.ahk`), no window: the reader on the shipped file (44 rows, the defaults table), the writer (unchanged model = same bytes for LF, CRLF, mixed, BOM, no final newline; one change = one line, the action column kept, back again = the input; 44 changes at once), hand-edited shapes (read-only scope and reason), every finding (F1 to F9, every row of the Windows table; `keyboard-keys.ahk` is loaded as `main.ahk` loads it; F9 also for a keyboard row skipped at start because `hotkeys.ahk` had its chord), the start cross-check (`crosscheck`: hotkeys.ahk's shortcuts registered and the keyboard keys bound give 0 differences), `Shortcut` (`Parse`, `Hotkey`, `Key`, `Text`, `Id`; `Text` gives today's hints for every default), real files (`files`: a byte order mark read whole, the backup of a read-only file twice, the put-back done, refused and missing, the file losing a row while open keeps the current row by id). Expected text is made with the test's own search-and-replace on the shipped `hotkeys.ahk`. |
| `keyboard-test.ahk table\|format\|bind\|all` | `keyboard-keys.ahk` and its binder `scripts\shortcuts\snap-keyboard.ahk` in process. `table`: the 35 rows as the design gives them, every snap, layout and the picker once, all bound at load into `Shortcut.Keyboard`, none into `Shortcut.Bound`. `format`: the file read as text with Keymap Studio's grammar (the design's exact regexes: the table's `]` in column 0; an indented closer and a second opener are errors) gives the loaded table, and the `LayoutRows` / `SplitRows` tables of the library read as text give the loaded names and cells (the pictures the Studio draws). `bind`: made-up tables: a key without its own modifiers, an unknown key, a function that is not a snap, a string, the same chord twice each throw and bind nothing (none of the table's good rows before the bad one exists as a hotkey afterwards); chords already in `Shortcut.Bound` skipped, listed, named in the message and kept in `Shortcut.KeyboardSkipped`. |
| `editor-keys.ahk <parts>` | The shortcut editor through a running `main.ahk` (`test/vm.sh main`, which sets `SNAP_EDITOR_LOG=C:\ahk-gordon\out\editor.jsonl`), from another process: the real Ctrl+Win+Alt+S, keys and clicks as a keyboard and a mouse send them. Parts: `list`, `cancel`, `apply`, `modifier`, `conflicts`, `leave`, `badfile`, `startfail`, `readonly`, `bom`, `rofile`, `changed`, `novalidate`, `slowload` (`all`), `shots`; each part's checks are in the header. What the window shows is read from the editor's log (a `model` line with every row, a `view` line after every drawing); whether a shortcut works by pressing it at a test window and reading its frame. Restarts `main.ahk` itself (with the same environment variables) and puts `hotkeys.ahk` back to the shipped bytes after every part. |
| `capture-probe.ahk [suspend=0] [drain=0] [capture=0] [hotkeys=0] [dark=1]`, `capture-drive.ahk <parts>`, `capture-stop.ahk` | Design stage of the shortcut editor (`docs/shortcut-editor-design.md` sections 6 and 12): can an AutoHotkey window record a whole chord, Win included, without Windows or the script's own hotkeys acting on it? `capture-probe.ahk` is a resident window with hotkeys of the same kinds as `main.ahk` and the capture as designed (an `InputHook` that takes every key, hotkeys suspended, started only when no key is down, kept until every key is up). `capture-drive.ahk`, a separate process, presses chords at it as a keyboard does and prints per chord what was recorded, which hotkeys fired, the foreground window, the windows that appeared and whether the probe moved. Parts: `hotkey`, `win`, `windows`, `mods`, `repeat`, `held`, `all`; `control` and `free` with the probe started `capture=0` (`hotkeys=0` for `free`: what Windows itself does with Ctrl+Win+Alt+S); `lock` (a sent Win+L). `capture-stop.ahk` ends the probe. Run the pair as one host command under `winvm lock`. Not the editor. |
| `reload-probe.ahk` | Design stage of the shortcut editor (section 8 and 12): builds a sandbox script in `C:\ahk-gordon\run\reload-probe` that rewrites its own `#Include` file and restarts itself, with a good file, a syntax error, a key name that fails only when `Hotkey()` runs, and a `;` in a key string; reports per scenario what `/Validate` returned and how long it took, which instances started, which dialogs appeared, and whether the backup was put back by the old or the new instance. Stops only its own processes. |
| `showprobe.ahk`, `dwmfloor.ahk` | Diagnostics of this VM's compositor: how long a pre-drawn popup takes to reach the screen after ShowWindow, an uncloak or a move from off the screen (`showprobe`); how long a repaint of a visible window takes to be seen by a screen grab (`dwmfloor`). |
| `run-all.sh` | Host side: every display, every scenario, artifacts, exit code. |
| `appbar.ahk left 61 top 41`, `off` | Resident docked bars that shift and shrink the work area (display D5, scenario 24). |
| `late.ahk` | Test window that widens itself by 10 px 60 ms after its first resize (scenario 20). |
| `stall.ahk [linger=ms]` | Test window whose thread stops answering for 9 s (scenario 19, `split-keys.ahk refused`); `linger=` keeps it open, answering, that long afterwards. |
| `insetprobe.ahk [kind,...]` | Every registered sizable test app maximized, then restored onto a cell with its maximized insets (step 8): its maximized insets, its restored ones and how far its maximized frame overhangs the work area, one JSON line each (design section 4 step 8, fix round 1 of section 19). |
| `fgprobe.ahk` | Resident: logs every `EVENT_SYSTEM_FOREGROUND` and every shell-hook activation (`HSHELL_WINDOWACTIVATED`, `HSHELL_RUDEAPPACTIVATED`) to `C:\ahk-gordon\out\fgprobe.jsonl`, to see which activations a script is told of (design section 19, *Recency*). Stop it by its pid. |
| `stopmain.ahk` | Ends a running `main.ahk` the normal way (`test/vm.sh main-stop`). |
| `vm.sh` | Host side: sync (also `main.ahk`, `hotkeys.ahk`, `lib\` to `C:\ahk-gordon`), run, bg, `main`, `main-stop`, screenshot, `pullout`. |

Window kinds (`apps.ahk kinds` prints the table): `win32` (Font Viewer), `regedit`, `charmap`
(fixed dialog), `notepad` (Windows 11 Notepad), `explorer`, `conhost`, `terminal`, `edge`, `vscode`
(Electron, portable copy in `C:\ahk-gordon\apps\vscode`), `calc` (UWP), optional `settings`, `paint`,
`taskmgr`; AutoHotkey Gui kinds `gui-resize`, `gui-fixed`, `gui-tool`, `gui-tool-resize`,
`gui-borderless`, `gui-nocaption-resize`, `gui-nocaption-border`, `gui-minmax` (400x300 to 900x600
client), `gui-pmv2`, `gui-unaware` (DPI-unaware window), `ahk-main`, optional `gui-ontop`.

## The layout picker's tests

`run-all.sh` runs `picker-test.ahk pixels` at D1, D3 and D4, `model`, `gone` and `gdi` at D1, `picker-keys.ahk all
regedit notepad explorer` at D1 and D4 with the same `main.ahk` the hotkey scenarios use, and D4-live:
`main.ahk` started at 1280x800 100%, the display switched to 1920x1080 150% under it, then
`picker-keys.ahk pixels,tiles` (the panel must be pixel-exact at 144 DPI and the clicks must hit; section 11
check B of the picker design). Output in `test/artifacts/run-<stamp>/<display>-picker.jsonl`.

What the checks compare is written in `lib/pickgeo.ahk` from the design document, not taken from the
picker: a mistake in the picker's arithmetic shows up as a pixel mismatch, and `picker-test.ahk model`
also compares the picker's own `Geometry()` with it and with the literal numbers of design section 2.3.
Timing from another process: the picker key's Space press to the first screen grab in which the panel's
four corners, tile 1's block and the last grid tile are all there (a grab waits for a compositor frame,
about 16 ms, so on-screen times are quantized); a click (or Enter) to the DWM frame on the cell. The
picker's own log line `open` gives the time inside the script and the time of each step.

To look at the picker yourself: `test/vm.sh bg picker-test.ahk show=first [theme=dark] [backdrop]` (more
states in the script's header), `test/vm.sh shot name`, then `test/vm.sh run picker-test.ahk stop`.

## The layouts' tests

`run-all.sh` runs `split-keys.ahk all` at D1 and D4 through the same `main.ahk` as the hotkey scenarios
(its last part, `zorder`, restarts `main.ahk`). Output in `test/artifacts/run-<stamp>/<display>-split.jsonl`,
screenshots `<display>-split-<case>.png` (over magenta) and `-green.png` beside it.

Which windows a press must take, which place each one gets and the cells are written out again in the
script (`SPLITS`, `Cell`), not taken from the library. The gap count is the two-backdrop method below with one
more condition: the window adds nothing to the pixel (its green channel over magenta and its red and blue
over green are 4 or less; real desktop reads 0 there, shadowed or not). The rule of step 4 alone also counts
a translucent border pixel lying under the active window's shadow: `521452` over magenta and `145214` over
green, 258 pixels of Explorer's top border row under Windows Terminal at D1, inside Explorer's frame. That
count is still printed (`looseRulePixels`). A window held back by its own minimum size (Edge in a 25%
column) overlaps its neighbour by design; that overlap is printed apart (`sizeLimitOverlapPixels`) and does
not fail, a gap would.

Not testable with synthetic keys: holding a layout key down (key repeat). AutoHotkey does not count keys
sent by another program as physically held, so the guard that ignores key repeats lets every synthetic
repeat through; a real keyboard was not tried.

## The saved arrangements' tests

`run-all.sh` runs `save-test.ahk model,file,taskbar` at D1, `save-test.ahk torect` at D1 and D4, and
`save-keys.ahk all` at D1 and D4 through `main.ahk` started again with `SNAP_SAVE_LOG=C:\ahk-gordon\out\save.jsonl`
and `SNAP_SAVE_FILE=C:\ahk-gordon\run\saved-arrangements.ini` (`test/vm.sh main` sets both). Output in
`test/artifacts/run-<stamp>/<display>-save.jsonl`.

The harness shares no code with the library: it walks the stacking order for the windows Alt+Tab would
show, reads frames, states and restore rectangles itself, parses the slot file with its own reader and
checks every frame against the one it read before the save. Each restore line carries the time from the
key-down event to the last change of any watched window (`keyToLastWindowMs`), the library's own time
(`inScriptMs`, which also covers stacking and focus), the match tier of every entry (`how`) and the tooltip.

Windows of other threads on the shared VM (a Windows Terminal running a dev server, an Electron app, a
firewall prompt) would be saved, restored and taken as fills. `save-keys.ahk` hides them for the run
(`SW_HIDE`; their programs keep running), lists them in its first output line and in
`C:\ahk-gordon\run\save-keys-hidden.txt`, and shows them again at the end, also when it stops on an error.
The firewall prompt lives in a window band that `WinGetList` does not list; it is found with
`WindowFromPoint` and is never answered.

The `shots` part makes the README's pictures over the real wallpaper: `C:\ahk-gordon\out\arrangement-*.png`,
copied to `docs/screenshots/` by hand after looking at them (and reduced to 256 colours with Pillow). It
uses Notepad, not Edge (the test Edge has a second taskbar button beside the pinned one), opens a blank tab
in it and closes it again afterwards, activates windows with a click, not `WinActivate` (a refused
activation leaves a red taskbar button), closes OneDrive's reminder pop-ups and puts the pointer in the
bottom-right corner (the VM draws it into the picture). Calculator, which `apps.ahk` opens in the
background, still had a red button in picture 1 in about one run of three; look before copying.

Not tested here: two real monitors (the monitor rules are tested with made-up monitor lists in `model`),
a taskbar on another edge, taskbar overflow, "never combine", a non-elevated script with elevated windows,
a fill candidate that does not answer (L18b), fills that cannot take their spot's size (L19), the display
changed between save and restore (L23).

## The shortcut editor's tests

`run-all.sh` runs `editor-test.ahk all` at D1 and `editor-keys.ahk all` at D1 and D4, after the saved
arrangements, with `main.ahk` started again by `test/vm.sh main`. Output in
`test/artifacts/run-<stamp>/<display>-editor.jsonl`.

`editor-keys.ahk` changes `C:\ahk-gordon\hotkeys.ahk` on purpose (an Apply writes it; `badfile`,
`startfail`, `readonly`, `bom`, `changed`, `novalidate` and `slowload` write hand-edited fixtures; `rofile`
sets the read-only attribute and takes it off again; `novalidate` and `slowload` start `main.ahk` with
`SNAP_EDITOR_VALIDATE=0`, and `slowload` makes loading slow with a generated `#Include` of about 400,000
lines in `C:\ahk-gordon\run`, deleted afterwards) and puts the bytes it found at its start back after
every part and when it exits, then restarts `main.ahk`; `test/vm.sh sync` copies the repo's file again
before every run anyway. A capture owns the whole keyboard of the shared desktop for up to 15 s, so run it
under `winvm lock` only; every part ends by checking that no modifier key is left down.

The `shots` part makes the README's pictures: `C:\ahk-gordon\out\shortcuts-*.png`, each the editor's
frame plus 40 px of the real wallpaper (no other window is opened; the taskbar is outside the cut), the
pointer parked in the work area's top-right corner, outside the picture. The dark picture switches
`AppsUseLightTheme` to 0 and puts the value back. Copied to `docs/screenshots/` by hand after looking at
them, as full-colour PNGs (256 colours shifted the white and the wallpaper, and median cut turned the
title bar's green icon grey).

Not tested here: a real keyboard (Win+L and Ctrl+Alt+Delete sent by a program are recorded like any
chord; the real ones are Windows' and Dan's manual checks M1 to M5 in the design), two monitors, the tray
menu item (another process cannot read the script's menu; the item calls the same `Open`), pixel-exact
drawing (the picker has `pickgeo.ahk`; the editor was checked by eye in the screenshots at 100% and 150%).

## The gap test (how to see a one-pixel gap)

1. Tile the windows.
2. Put a loud backdrop under them: `EnsureBackdrop()` + `RaiseOverBackdrop(hwnds)` inside a script, or
   `test/vm.sh bg backdrop.ahk` for screenshots taken from the host.
3. Grab the screen twice, backdrop magenta `FF00FF`, then green `00FF00`.
4. A pixel is desktop showing through only if it is a magenta shade in the first grab (green channel
   <= 20, red and blue within 12 of each other, red >= 40) **and** a green shade in the second. One
   colour alone gives false hits: app icons and text do contain dark magenta pixels (259 of them in
   the first six-window run), and a neighbour's drop shadow darkens the backdrop to as low as `680068`.
5. Desktop pixels within 10 px of a cell corner are rounded corners; anywhere else they are a gap.

`tile.ahk` does all of this and prints `gapPixels`, `cornerPixels`, `overlapPixels`. From the host:

```bash
test/vm.sh run tile.ahk 3x2 notepad explorer conhost vscode win32 regedit name=demo
test/vm.sh pull C:/ahk-gordon/out/tile-demo.png tile-demo.png
test/vm.sh pull C:/ahk-gordon/out/tile-demo-green.png tile-demo-green.png
test/gapcheck.py test/artifacts/tile-demo.png test/artifacts/tile-demo-green.png --work 0,0,1280,752 --grid 3x2
```

or with `winvm screenshot` only (the layout must already be on screen):

```bash
test/vm.sh bg backdrop.ahk        && test/vm.sh shot m
test/vm.sh bg backdrop.ahk green  && test/vm.sh shot g
test/vm.sh run backdrop.ahk off
test/gapcheck.py test/artifacts/m.png test/artifacts/g.png --work 0,0,1280,752 --grid 3x2
```

Controls that must behave as stated, or the test itself is broken: `naive` must report tens of
thousands of gap pixels; a compensated run of windows that fit their cells must report 0.

## Traps found while building this

- Scripts run **elevated** on the VM (UAC is off, `winvm gui` uses a highest-privilege task). A
  non-elevated script cannot move elevated windows; that case is not covered here.
- A runtime error in AutoHotkey opens a dialog and hangs `winvm gui` until its timeout. Including
  `lib/winprobe.ahk` installs an `OnError` handler that prints to stderr and exits instead.
- AutoHotkey names are case-insensitive: a loop variable `j` collides with the function `J()`, `g`
  with `G`.
- A background script cannot raise a window with `SetWindowPos(HWND_TOP)`. `ToTop()` in the library
  makes it topmost and then not-topmost again.
- A window covering the whole monitor counts as full-screen and the taskbar drops behind it. The
  backdrop covers the work area only.
- Windows that were snapped by Windows itself stay "arranged" after a `WinMove` (square corners,
  different border). `EnsureRestored()` clears that; `pixelcheck.ahk arranged` measures it on purpose.
- `Sleep` has 15 ms granularity unless `winmm\timeBeginPeriod(1)` is called (the probes do).
- `EVENT_SYSTEM_FOREGROUND` is not raised for every activation: of 7 `WinActivate` calls from a test
  script, 3 raised no event in any process listening (`main.ahk` and a separate logger), although each
  window became the foreground window. Do not use a foreground hook alone to know which window was active
  last. The shell hook (`RegisterShellHookWindow`, what the taskbar follows) reported every one of 15 in
  `fgprobe.ahk`; the layouts use both, and only for always-on-top windows.
- An AutoHotkey hotkey whose thread turns Critical off before it ends drops a press of the same hotkey that
  came in meanwhile (its thread is still running), while a key-up hotkey queued with it runs at once. The
  layout keys stay Critical to the end of their thread and are buffered (`Hotkey(..., "B")`).
- `ToTop()` (topmost, then not topmost) also clears always-on-top on the windows the raised window owns:
  `split-keys.ahk ownedtop` sets its palette's `+AlwaysOnTop` again after its own `ToTop`.
- Starting a script file that is already running (a resident mode plus a second mode) opens AutoHotkey's
  "replace the running instance?" dialog and hangs `winvm gui` until its timeout. Such scripts need
  `#SingleInstance Off`.
- Hotkeys that AutoHotkey implements with its keyboard hook ignore keys sent by another script at the
  default send level: `^#!Left` did not fire, `^#!d` did. Set `SendLevel 1` in the sending script.
- A topmost test window (`gui-ontop`) stays above the backdrop and spoils pixel checks and screenshots.
  Minimize it first.
- Each `BitBlt` from the screen waits for a DWM frame (about 16 ms). Grab one rectangle per sample, not
  four.
- More name collisions (saved arrangements): a class's property and method may not differ only in case
  (`static _uia` and `static _Uia()`: "Property is read-only"), and a nested function may not share a name
  with a local variable (`R()` and `r`, `Pid()` and `pid`, `Rc()` and a loop variable `rc`).
- A ` ;` inside a quoted string starts a comment in AutoHotkey: the rest of the line is gone.
- `WinActivate` from `main.ahk` waits `A_WinDelay` (100 ms) after activating; a restore sets `SetWinDelay(-1)`
  for its own thread. Plain `SetForegroundWindow` from `main.ahk` after a synthetic hotkey failed every
  time; with its input attached to the foreground window's thread and the target's, it worked (26 ms).
- An AutoHotkey tooltip has no window text: `WinGetTitle` and `WinGetText` return "". `save-keys.ahk` reads
  it with `TTM_ENUMTOOLSW` and `TTM_GETTEXTW` through memory allocated in `main.ahk`'s process.
- `apps.ahk open terminal` opens its window inside the Windows Terminal process another thread may already
  run, and `apps.ahk close` kills stragglers by process id. The saved-arrangement tests do not use the
  `terminal` kind.
