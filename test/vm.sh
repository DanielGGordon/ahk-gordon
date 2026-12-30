#!/usr/bin/env bash
# test/vm.sh -- run this repo's AutoHotkey test scripts on the Windows 11 VM (winvm).
#
#   test/vm.sh sync                       copy main.ahk, hotkeys.ahk, keyboard-keys.ahk, script-keys.ahk, lib\,
#                                         scripts\ to C:\ahk-gordon and test/*.ahk, test/*.ps1, test/lib,
#                                         test/scripts to C:\ahk-gordon\test (scripts\ and test\scripts\ on the
#                                         VM are emptied first: they hold exactly this checkout's scripts)
#   test/vm.sh run <script.ahk> [args]    sync, run in the desktop session, print its stdout (JSON lines);
#                                         scripts\<Name>-test.ahk runs a script's test from test/scripts
#   test/vm.sh bg  <script.ahk> [args]    sync, start detached (resident scripts)
#   test/vm.sh main                       sync, (re)start C:\ahk-gordon\main.ahk detached (the real hotkeys),
#                                         with SNAP_PICKER_LOG=C:\ahk-gordon\out\picker.jsonl (the picker's log)
#                                         and SNAP_SPLIT_LOG=C:\ahk-gordon\out\split.jsonl (one line per layout),
#                                         SNAP_SAVE_LOG=C:\ahk-gordon\out\save.jsonl (one line per save / restore)
#                                         and SNAP_SAVE_FILE=C:\ahk-gordon\run\saved-arrangements.ini
#                                         and SNAP_EDITOR_LOG=C:\ahk-gordon\out\editor.jsonl (the shortcut editor)
#                                         and AHK_SCRIPT_LOG=C:\ahk-gordon\out\scripts.jsonl (one line per script run)
#   test/vm.sh main-stop                  stop main.ahk
#   test/vm.sh shot <name>                desktop screenshot -> test/artifacts/<name>.png
#   test/vm.sh pull <remote> <name>       copy a VM file -> test/artifacts/<name>
#   test/vm.sh pullout <dir>              copy C:\ahk-gordon\out\* -> test/artifacts/<dir>/ and empty it on the VM
#
# TIMEOUT=seconds overrides the 180 s limit of `run`. The VM must be up (`winvm up`).
# Scripts run ELEVATED (winvm gui uses a highest-privilege scheduled task); see docs/research/vm-setup.md.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ART="$ROOT/artifacts"
AHK='"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"'

REPO=$(cd "$ROOT/.." && pwd)

sync() {
  local stage; stage=$(mktemp -d)
  mkdir -p "$stage/ahk-gordon/test"
  cp "$ROOT"/*.ahk "$stage/ahk-gordon/test/" 2>/dev/null || true
  cp "$ROOT"/*.ps1 "$stage/ahk-gordon/test/" 2>/dev/null || true
  cp -r "$ROOT/lib" "$stage/ahk-gordon/test/"
  [ ! -d "$ROOT/scripts" ] || cp -r "$ROOT/scripts" "$stage/ahk-gordon/test/"
  cp "$REPO/Install.ahk" "$REPO/main.ahk" "$REPO/hotkeys.ahk" "$REPO/keyboard-keys.ahk" "$stage/ahk-gordon/"
  [ ! -f "$REPO/script-keys.ahk" ] || cp "$REPO/script-keys.ahk" "$stage/ahk-gordon/"
  cp -r "$REPO/lib" "$stage/ahk-gordon/"
  [ ! -d "$REPO/scripts" ] || cp -r "$REPO/scripts" "$stage/ahk-gordon/"
  winvm ssh 'Remove-Item -Recurse -Force C:\ahk-gordon\scripts, C:\ahk-gordon\test\scripts -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force C:\ahk-gordon\run, C:\ahk-gordon\out | Out-Null' >/dev/null
  winvm push "$stage/ahk-gordon" C:/ >/dev/null
  rm -rf "$stage"
}

stop_main() {
  winvm gui --timeout 30 "$AHK /ErrorStdOut C:\\ahk-gordon\\test\\stopmain.ahk" || true
  winvm ssh 'Get-CimInstance Win32_Process | ? { $_.Name -like "AutoHotkey*" -and $_.CommandLine -match "ahk-gordon\\main.ahk" } | % { Stop-Process -Id $_.ProcessId -Force }' >/dev/null || true
}

cmd=${1:-}; shift || true
case $cmd in
  sync) sync ;;
  run)  sync; s=$1; shift
        winvm gui --timeout "${TIMEOUT:-180}" "$AHK /ErrorStdOut C:\\ahk-gordon\\test\\$s $*" ;;
  bg)   sync; s=$1; shift
        winvm gui --detach "$AHK /ErrorStdOut C:\\ahk-gordon\\test\\$s $*" ;;
  main) sync; stop_main
        # the picker logs every open / pick / close here (scripts\windows\snap-picker.ahk reads SNAP_PICKER_LOG at start)
        # and the multi-window layouts one line per press (lib\snap-split.ahk reads SNAP_SPLIT_LOG at start)
        # and the saved arrangements one line per press and their slots in a file of their own (scripts\windows\snap-save.ahk)
        winvm gui --detach "set SNAP_PICKER_LOG=C:\\ahk-gordon\\out\\picker.jsonl&& set SNAP_SPLIT_LOG=C:\\ahk-gordon\\out\\split.jsonl&& set SNAP_SAVE_LOG=C:\\ahk-gordon\\out\\save.jsonl&& set SNAP_SAVE_FILE=C:\\ahk-gordon\\run\\saved-arrangements.ini&& set SNAP_EDITOR_LOG=C:\\ahk-gordon\\out\\editor.jsonl&& set AHK_SCRIPT_LOG=C:\\ahk-gordon\\out\\scripts.jsonl&& $AHK C:\\ahk-gordon\\main.ahk" ;;
  main-stop) stop_main ;;
  shot) mkdir -p "$ART"; winvm screenshot "$ART/$1.png" ;;
  pullout) mkdir -p "$ART/$1"
        winvm pull 'C:/ahk-gordon/out/.' "$ART/$1" >/dev/null
        winvm ssh 'Remove-Item -Force C:\ahk-gordon\out\*' >/dev/null || true ;;
  pull) mkdir -p "$ART"; winvm pull "$1" "$ART/$2" ;;
  *)    sed -n '2,23p' "${BASH_SOURCE[0]}"; exit 2 ;;
esac
