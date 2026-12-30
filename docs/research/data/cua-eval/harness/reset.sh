#!/usr/bin/env bash
# reset.sh <t1..t5> -- fresh desktop for one run: close every test window and stray dialog, display D1,
# restart main.ahk, open the task's windows, put them in the start state, check the start state fails the judge.
set -uo pipefail
S=$(cd "$(dirname "$0")" && pwd); R=/home/dgordon/.t3/worktrees/ahk-gordon/t3-766da902-f0066317f0cede3a/test
AHK='"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"'
task=$1
case $task in t1|t5) kinds="win32 regedit notepad";; t2) kinds="notepad";; t3|t4) kinds="win32 notepad";; *) echo "bad task"; exit 2;; esac
winvm ssh 'Get-CimInstance Win32_Process | ? { $_.Name -like "AutoHotkey*" -and $_.CommandLine -match "ahk-gordon\\eval\\(dialog|act)\.ahk" } | % { Stop-Process -Id $_.ProcessId -Force }; Remove-Item -Force C:\ahk-gordon\eval\out\dialog.txt -ErrorAction SilentlyContinue; Remove-Item -Force C:\ahk-gordon\out\* -ErrorAction SilentlyContinue' >/dev/null 2>&1
( cd "$R" && ./vm.sh run apps.ahk close ) >/dev/null 2>&1
st=$( cd "$R" && ./vm.sh run display.ahk status 2>/dev/null )
if ! grep -q '"workArea":"0,0 1280x752"' <<<"$st" || ! grep -q '"scalePercent":100' <<<"$st"; then
  ( cd "$R" && ./vm.sh run display.ahk scale 100 && ./vm.sh run display.ahk set 1280x800 ) >/dev/null 2>&1
fi
"$S/push-eval.sh"
( cd "$R" && ./vm.sh main ) >/dev/null 2>&1
sleep 2
( cd "$R" && ./vm.sh run apps.ahk open $kinds ) >/dev/null 2>&1 || { echo "reset: apps open failed"; exit 3; }
winvm gui --timeout 60 "$AHK /ErrorStdOut C:\\ahk-gordon\\eval\\setup.ahk $task" || { echo "reset: setup failed"; exit 3; }
sleep 1
j=$(winvm gui --timeout 60 "$AHK /ErrorStdOut C:\\ahk-gordon\\eval\\judge.ahk $task")
echo "$j"
grep -q '"pass":0' <<<"$j" || { echo "reset: start state already passes or judge failed"; exit 3; }
