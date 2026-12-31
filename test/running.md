# Running the Windows tests

[← All shortcuts](../README.md)

Run these commands from the repository root. Use `winvm lock --` around desktop tests.
For a sequence such as starting the main script and pressing its shortcuts, hold the lock for the whole sequence.
Release your lease with `winvm down` when finished.

## Recreate the README screenshots

The clipboard and layout picker examples use the real panels with sample text and images.
They leave the system clipboard and existing pins alone. On a Windows 11 VM at 100% scaling, run

```bash
winvm up
winvm lock -- test/vm.sh run readme-shots.ahk
winvm lock -- test/vm.sh run installer-test.ahk shots
winvm lock -- test/vm.sh run zip-update.ahk shots
for name in install update clipboard-1-history clipboard-2-images clipboard-3-batch clipboard-4-ocr picker-1-layouts picker-2-sixths; do
    winvm pull "C:/ahk-gordon/out/$name.png" "docs/screenshots/$name.png"
done
winvm down
```

The OCR screenshot needs an English Windows OCR language. For the ScreenSnappy editor, use **PrtSc** on a sample window, draw an arrow and a black box with **B**, then capture the editor from the host. Keep all notifications and private information outside the frame.

Use the `shots` modes of `editor-keys.ahk` and `save-keys.ahk` for the other panels.
Inspect each PNG before committing it.

## Browser arrangements

On a disposable desktop with Chrome and Firefox installed, complete first-run setup and close
both browsers first. Run `winvm lock -- test/vm.sh run browser-pages.ahk`. The test visits
example.org and example.com, saves the two windows, closes and reopens them and checks a second
restore for duplicate windows. Pass `chrome` or `firefox` after the script name to test
two windows of that browser. It uses a temporary arrangement file. The matching and storage
tests in `save-test.ahk model,file` run without browsers or network access.

## Test commands

```bash
winvm up
winvm lock -- test/vm.sh run zip-update.ahk            # local ZIP, startup checks, cancellation, selection, rollback
winvm lock -- test/vm.sh run installer-test.ahk        # isolated install, sign-in, reselect, ScreenSnappy
winvm lock -- test/vm.sh run clipboard-ocr.ahk         # installed OCR language, real images and pastes
winvm lock -- test/vm.sh run clipboard-test.ahk        # formats, privacy, pins, limits, paste
winvm lock -- test/vm.sh run clipboard-restart.ahk     # clips kept by reload and update, forgotten on Exit, encryption, timing
winvm lock -- test/vm.sh run clipboard-mouse.ahk       # real clicks, header drag and manual paste
winvm lock -- test/vm.sh run clipboard-images.ahk      # standalone picture pin, restart, thumbnail and pasted pixels
winvm lock -- bash -c 'trap "test/vm.sh main-stop" EXIT; test/vm.sh main && test/vm.sh run clipboard-keys.ahk'
test/run-all.sh                 # the whole plan at 1280x800, 1360x768, 1219x711 (docked bars), 1920x1080 at 150% and 125%
test/run-all.sh D1              # one display only
TIMEOUT=900 test/vm.sh run snap-test.ahk 8 display=D1        # one scenario
TIMEOUT=900 test/vm.sh run snap-test.ahk tiling display=D1   # every tiling scenario
test/vm.sh main && test/vm.sh run picker-keys.ahk all regedit # the picker through its real hotkey, mouse and keys
test/vm.sh main && TIMEOUT=600 test/vm.sh run split-keys.ahk all tag=D1   # the six layouts through Ctrl+Win+Alt+1..6
test/vm.sh main && TIMEOUT=900 test/vm.sh run save-keys.ahk all tag=D1    # saved arrangements through Ctrl+Win+Alt+F1..F7
test/vm.sh main && test/vm.sh run save-keys.ahk shots                       # the arrangement screenshots, into C:\ahk-gordon\out
test/vm.sh main && TIMEOUT=900 test/vm.sh run editor-keys.ahk all            # the shortcut editor: real window, Apply, restart, roll-backs
test/vm.sh main && test/vm.sh run editor-keys.ahk shots                      # its pictures, into C:\ahk-gordon\out
test/vm.sh run editor-test.ahk all                                           # its reader, writer and warnings in process
test/vm.sh run keyboard-test.ahk all                                         # keyboard-keys.ahk: the table, its format, the binder
test/vm.sh run script-keys-test.ahk                                          # script-keys.ahk and scripts\: format, table, binder
bash test/forge-check.sh PauseChrome                                         # one script's whole ladder (scripts/README.md)
bash test/update-test.sh                                                     # the Update key: a real clone, remote and restarts
bash test/update-test.sh <sha>                                               # the same over the real history <sha>..HEAD
test/vm.sh main && test/vm.sh run snap-keys.ahk keys=keyboard notepad        # the 28 keyboard snap chords through main.ahk
test/vm.sh main && test/vm.sh run chord-tap.ahk                              # those chords tapped as fast as a keyboard sends them: no modifier stays down
test/vm.sh main && TIMEOUT=600 test/vm.sh run split-keys.ahk layouts keys=keyboard tag=D1   # the six layouts by their keyboard chords
TIMEOUT=600 test/vm.sh run save-test.ahk all                                 # saved arrangements in process: matching, monitors, file, ToRect
TIMEOUT=600 test/vm.sh run picker-test.ahk pixels tag=D1      # every picker screen and state, pixel for pixel
```

`test/run-all.sh` exits non-zero if any scenario fails: any gap or overlap pixel, any frame not on its
cell, any snap of 400 ms or more, desktop showing inside a window's frame, Notepad's access-key badges
after a hotkey, a layout key that takes the wrong windows, puts one in the wrong place, moves the focus or
takes 400 ms or more to the last window, a restored arrangement with any frame off by a pixel, a wrong
state, stacking or focus, a wrong fill, or 400 ms or more to the last window, a shortcut editor that
lists a key wrongly, changes more than the key's own line, leaves the old key working or the new one not,
misses a warning, writes on Cancel, or does not put the file back when AutoHotkey refuses it. Screenshots of every measured layout (over a magenta and a green
backdrop) and the JSON output land in `test/artifacts/run-<stamp>/` (git-ignored).

To look at a layout yourself, run one scenario in show mode: it snaps the windows through the library,
leaves them there and keeps the script alive (so they stay square-cornered) until stopped.

```bash
test/vm.sh bg snap-test.ahk 8 show=1               # scenario 8, step 1 (six sixths), real wallpaper behind
test/vm.sh shot sixths                             # -> test/artifacts/sixths.png
test/vm.sh bg snap-test.ahk 8 show=1 backdrop      # same over the loud magenta backdrop (green: backdrop=green)
test/vm.sh bg snap-test.ahk 8 show=1 border=757575 # with opaque window borders
test/vm.sh run snap-test.ahk stop                  # end it (corners restored)
```

The picker has the same kind of show mode: it opens the panel on a test window in a given state and leaves
it on the screen.

```bash
test/vm.sh bg picker-test.ahk show=first            # the first screen (theme=dark for the dark one)
test/vm.sh bg picker-test.ahk show=grid:Sixths:2,2  # the sixths grid with the bottom-centre cell under the pointer
test/vm.sh run picker-test.ahk stop
```

The scenarios, their steps, how gap and overlap are measured, and what a seam looks like up close
are in [`test/README.md`](../test/README.md).

The placement suite uses Windows 11 and simulated keystrokes. Multi-monitor layouts and
mixed DPI use synthetic monitor lists or changes to one display. The suite does not exercise
a real second monitor, Windows 10, secondary taskbars, overflow, auto-hide, or moving elevated
windows from a non-elevated script. Office, Qt and Java apps are also outside the suite.
Scales above 150% were checked manually for the see-through line only.
