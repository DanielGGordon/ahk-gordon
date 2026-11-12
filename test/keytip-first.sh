#!/usr/bin/env bash
# test/keytip-first.sh <n> [first-index] -- fix round 3: repeat the round-3 verifier's one key-tip sighting
# <n> times: close every test window, reopen the default set, restart main.ahk, then keytip-first.ahk (the
# first hotkey on Notepad, the way the verifier's driver sent it). Run it under `winvm lock` on the display
# the sighting happened on (1360x768 at 100%). One JSON line per try on stdout; a final count line.
# Screenshots of any try that showed key tips land in C:\ahk-gordon\out (test/vm.sh pullout <dir>).
# KEYLOG=1 also records every key event of each try with keylog.ahk (C:\ahk-gordon\out\keylog-try<i>.txt).
set -u
cd "$(dirname "${BASH_SOURCE[0]}")"
n=${1:-10}; i0=${2:-1}; hits=0
export TIMEOUT=300
for ((i = i0; i < i0 + n; i++)); do
  ./vm.sh main-stop >/dev/null 2>&1
  ./vm.sh run apps.ahk close >/dev/null 2>&1
  ./vm.sh run apps.ahk open >/dev/null 2>&1
  ./vm.sh main >/dev/null 2>&1
  sleep 3
  if [ "${KEYLOG:-0}" = 1 ]; then      # record every key event of the try (keylog.ahk, started after main.ahk)
    ./vm.sh bg keylog.ahk "try$i" >/dev/null 2>&1
    winvm ssh "\$n=0; while(!(Test-Path C:\\ahk-gordon\\run\\keylog-try$i.ready) -and \$n -lt 100){Start-Sleep -Milliseconds 100; \$n++}" >/dev/null
  fi
  line=$(./vm.sh run keytip-first.ahk "try$i" 2>&1 | tail -1)
  if [ "${KEYLOG:-0}" = 1 ]; then
    winvm ssh 'Set-Content C:\ahk-gordon\run\keylog.stop 1' >/dev/null; sleep 1
  fi
  echo "$line"
  case $line in *'"keytips":1'*) hits=$((hits + 1)) ;; esac
done
./vm.sh main-stop >/dev/null 2>&1
echo "{\"keytipFirstTries\":$n,\"from\":$i0,\"keytips\":$hits}"
