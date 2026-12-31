#!/usr/bin/env bash
# test/run-all.sh -- the whole automated test plan of docs/design.md section 11 on the Windows 11 VM.
#
#   test/run-all.sh                 displays D1 D2 D5 D4 D3 (default)
#   test/run-all.sh D1 D2           only these displays
#
# Per display: set the resolution / scale (and the docked bars of D5), reopen the test windows, run
# `snap-test.ahk all display=Dn`. D1 adds the hotkey scenarios (3, 26: main.ahk + snap-keys.ahk) and the
# un-snap pair 21 / 21b; D4 adds 22 and 32 (windows opened at 100%, then switched to 150%) and 26;
# D3 and D2 add 35 / 35c (windows opened at 150% / 125%, then switched down to 125% / 100%: bitmap-shrunk);
# D1 and D4 add keytip.ahk (Notepad's access-key badges after a hotkey, fix round 2).
# The layout picker (docs/picker-design.md section 9): picker-test.ahk pixels at D1, D3, D4 (every screen and
# state, light and dark, pixel for pixel, and the header's common baseline), model, gone and gdi at D1,
# picker-keys.ahk all at D1 and D4 (the real hotkey, mouse and keyboard through main.ahk; the focus part:
# the closed panel never keeps the keyboard focus), and D4-live: main.ahk started at 100%, the scale switched to
# 150% under it, then the panel's pixels and the clicks again (picker-keys.ahk pixels,tiles).
# The multi-window layouts (docs/design.md section 19): split-keys.ahk all at D1 and D4 through main.ahk.
# The saved arrangements (docs/layouts-save-design.md section 13): save-test.ahk model,file,taskbar at D1 and
# torect at D1 and D4 (in process); save-keys.ahk all at D1 and D4 (the real F-keys through main.ahk).
# The shortcut editor (docs/shortcut-editor-design.md section 11): editor-test.ahk all at D1 (reader, writer,
# findings in process), editor-keys.ahk all at D1 and D4 (the real window through main.ahk).
# The keyboard keys (keyboard-keys.ahk): keyboard-test.ahk all at D1 (table, format, binder in process), and at
# D1 through main.ahk snap-keys.ahk keys=keyboard and split-keys.ahk layouts,held keys=keyboard (a held layout
# chord splits once); picker-keys.ahk all includes Shift+Alt+F24 pressed (keyboard) and held (hold: opens once).
# Output: test/artifacts/run-<stamp>/<display>.jsonl plus the screenshots of every measured layout.
# The display goes back to 1280x800 at 100% at the end. Exit code 1 if anything failed.
# Needs the VM up (`winvm up`); never shuts it down.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
DISPLAYS=${*:-D1 D2 D5 D4 D3}
OUT=artifacts/run-$(date +%Y%m%d-%H%M%S)
mkdir -p "$OUT"
FAILED=()
export TIMEOUT=1500

say() { printf '\n=== %s\n' "$*" | tee -a "$OUT/run.log"; }

# run a VM script, append its stdout to a log, record failure under a label
step() {
  local label=$1 log=$2; shift 2
  say "$label: $*"
  ./vm.sh run "$@" >>"$OUT/$log" 2>&1
  local rc=$?
  tail -n 3 "$OUT/$log" | cut -c1-400 | tee -a "$OUT/run.log"
  if [ $rc -ne 0 ]; then FAILED+=("$label(rc=$rc)"); fi
}

display() {   # D1..D5 -> resolution and scale
  ./vm.sh run appbar.ahk off >/dev/null 2>&1 || true
  ./vm.sh run apps.ahk close >>"$OUT/run.log" 2>&1
  case $1 in
    D1|D5) res=1280x800;  scale=100 ;;
    D2)    res=1360x768;  scale=100 ;;
    D3)    res=1920x1080; scale=125 ;;
    D4)    res=1920x1080; scale=150 ;;
  esac
  ./vm.sh run display.ahk scale 100 >>"$OUT/run.log" 2>&1
  ./vm.sh run display.ahk set "$res" >>"$OUT/run.log" 2>&1
  ./vm.sh run display.ahk scale "$scale" | tee -a "$OUT/run.log"
  if [ "$1" = D5 ]; then
    ./vm.sh bg appbar.ahk left 61 top 41 >/dev/null
    sleep 6
    ./vm.sh run display.ahk status | tee -a "$OUT/run.log"
  fi
}

winvm up >/dev/null
for d in $DISPLAYS; do
  say "display $d"
  if [ "$d" = D4 ]; then
    # 22: windows of system-aware / unaware processes opened at 100%, then the scale changes under them
    display D1
    ./vm.sh run display.ahk set 1920x1080 >>"$OUT/run.log" 2>&1
    ./vm.sh run apps.ahk open gui-resize gui-unaware win32 gui-nocaption-resize ahk-main >>"$OUT/run.log" 2>&1
    ./vm.sh run display.ahk scale 150 | tee -a "$OUT/run.log"
    sleep 3
    step "$d-22" "$d.jsonl" snap-test.ahk 22,32 display=D4
  fi
  if [ "$d" = D3 ] || [ "$d" = D2 ]; then
    # 35 (fix round 3): Font Viewer and AutoHotkey Guis opened at a higher scale, then the scale lowered
    # under them, so Windows shrinks their bitmaps (D3: 150% -> 125%, D2: 125% -> 100%); 35c = the control
    display D1
    if [ "$d" = D3 ]; then res=1920x1080; hi=150; lo=125; else res=1360x768; hi=125; lo=100; fi
    ./vm.sh run display.ahk set "$res" >>"$OUT/run.log" 2>&1
    ./vm.sh run display.ahk scale "$hi" >>"$OUT/run.log" 2>&1
    ./vm.sh run apps.ahk open gui-resize win32 gui-nocaption-resize gui-tool-resize >>"$OUT/run.log" 2>&1
    ./vm.sh run display.ahk scale "$lo" | tee -a "$OUT/run.log"
    sleep 3
    step "$d-35" "$d.jsonl" snap-test.ahk 35c,35 "display=$d"
  fi
  if [ "$d" = D4 ]; then
    # picker D4-live: main.ahk started at 1280x800 100%, then the display switched to 1920x1080 150% under it
    display D1
    ./vm.sh main >/dev/null; sleep 3
    ./vm.sh run display.ahk set 1920x1080 >>"$OUT/run.log" 2>&1
    ./vm.sh run display.ahk scale 150 | tee -a "$OUT/run.log"
    ./vm.sh run apps.ahk close >>"$OUT/run.log" 2>&1
    sleep 3
    step "$d-picker-live" "$d-picker.jsonl" picker-keys.ahk pixels,tiles regedit
    ./vm.sh main-stop >/dev/null 2>&1
  fi
  display "$d"
  step "$d-all" "$d.jsonl" snap-test.ahk all "display=$d"
  if [ "$d" = D1 ] || [ "$d" = D3 ] || [ "$d" = D4 ]; then
    step "$d-picker-pixels" "$d-picker.jsonl" picker-test.ahk pixels "tag=$d"
  fi
  if [ "$d" = D1 ]; then
    step "$d-picker-model" "$d-picker.jsonl" picker-test.ahk model
    step "$d-picker-gone" "$d-picker.jsonl" picker-test.ahk gone
    step "$d-picker-gdi" "$d-picker.jsonl" picker-test.ahk gdi
  fi
  if [ "$d" = D1 ]; then
    step "$d-save-model" "$d-save.jsonl" save-test.ahk model,file,taskbar
    step "$d-editor-test" "$d-editor.jsonl" editor-test.ahk all
    step "$d-keyboard-test" "$d-keyboard.jsonl" keyboard-test.ahk all
  fi
  if [ "$d" = D1 ] || [ "$d" = D4 ]; then
    step "$d-save-torect" "$d-save.jsonl" save-test.ahk torect
  fi
  if [ "$d" = D1 ]; then
    step "$d-21" "$d.jsonl" snap-test.ahk 21 display=D1
    step "$d-21b" "$d.jsonl" snap-test.ahk 21b display=D1
  fi
  if [ "$d" = D1 ] || [ "$d" = D4 ]; then
    ./vm.sh main >/dev/null; sleep 3
    if [ "$d" = D1 ]; then step "$d-3" "$d-keys.jsonl" snap-keys.ahk explorer; fi
    # keyboard-keys.ahk: the 28 single-window chords a QMK keyboard sends (Ctrl+Shift+Alt+F13 ...)
    if [ "$d" = D1 ]; then step "$d-keyboard-keys" "$d-keyboard.jsonl" snap-keys.ahk keys=keyboard notepad; fi
    # the same chords tapped as fast as a keyboard sends them: no modifier may stay down
    if [ "$d" = D1 ]; then step "$d-chord-tap" "$d-keyboard.jsonl" chord-tap.ahk; fi
    step "$d-26" "$d-keys.jsonl" snap-keys.ahk notepad explorer edge taskmgr
    # fix round 2: no Notepad key tips after a Ctrl+Win+Alt hotkey, in every modifier release order
    step "$d-keytip" "$d-keys.jsonl" keytip.ahk
    # the layout picker through the same main.ahk: real hotkey, every tile by mouse and by keyboard, the grids
    step "$d-picker-keys" "$d-picker.jsonl" picker-keys.ahk all regedit notepad explorer
    # the multi-window layouts (Ctrl+Win+Alt+1..6) through the same main.ahk; its last part restarts main.ahk
    if [ "$d" = D1 ]; then step "$d-split-keyboard" "$d-keyboard.jsonl" split-keys.ahk layouts,held keys=keyboard "tag=$d-keyboard"; fi
    step "$d-split" "$d-split.jsonl" split-keys.ahk all "tag=$d"
    # the saved arrangements: main.ahk started again with its logs (split-keys' last part restarted it without
    # SNAP_SAVE_LOG / SNAP_SAVE_FILE)
    ./vm.sh main >/dev/null; sleep 3
    step "$d-save-keys" "$d-save.jsonl" save-keys.ahk all "tag=$d"
    # the shortcut editor: the real window, Apply, the restart, the roll-backs (it restarts main.ahk itself and
    # puts hotkeys.ahk back to the shipped file after every part)
    ./vm.sh main >/dev/null; sleep 3
    step "$d-editor" "$d-editor.jsonl" editor-keys.ahk all
    ./vm.sh main-stop >/dev/null 2>&1
  fi
  ./vm.sh pullout "${OUT#artifacts/}/$d" >/dev/null 2>&1 || true
done

say "restore the display and close everything"
./vm.sh run appbar.ahk off >/dev/null 2>&1 || true
./vm.sh run apps.ahk close >>"$OUT/run.log" 2>&1
./vm.sh run display.ahk scale 100 >>"$OUT/run.log" 2>&1
./vm.sh run display.ahk set 1280x800 >>"$OUT/run.log" 2>&1
./vm.sh run display.ahk status | tee -a "$OUT/run.log"

say "summary"
grep -h '"summary"' "$OUT"/*.jsonl | tee -a "$OUT/run.log"
if [ ${#FAILED[@]} -gt 0 ]; then
  echo "FAILED: ${FAILED[*]}" | tee -a "$OUT/run.log"
  exit 1
fi
echo "ALL PASSED ($DISPLAYS)" | tee -a "$OUT/run.log"
exit 0
