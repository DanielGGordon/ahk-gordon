#!/usr/bin/env bash
# test/forge-check.sh -- the test ladder of one script in scripts\ (scripts/README.md, "The checks"), on the
# Windows VM. Keymap Studio's AHK forge runs it before anything reaches GitHub; run it by hand the same way.
#
#   bash test/forge-check.sh <Name> [all|validate|load|behaviour]
#
#   1 sync       test/vm.sh sync (main.ahk, the key files, lib\, scripts\, test\ to C:\ahk-gordon)
#   2 validate   AutoHotkey's /Validate of main.ahk, and of test/scripts/<Name>-test.ahk when it exists; a load-time
#                warning (#Warn VarUnset / Unreachable, sent to stdout) fails it like an error
#   3 table      script-keys-test.ahk in process: the grammar of script-keys.ahk, every row bound, none skipped,
#                no clash with hotkeys.ahk or keyboard-keys.ahk, every script's header and body rules
#   4 load       test/vm.sh main (AHK_SCRIPT_LOG=C:\ahk-gordon\out\scripts.jsonl, emptied first): 5 s later
#                main.ahk still runs, no AutoHotkey error window, and the run log's bind line shows every row
#                of script-keys.ahk bound, none skipped; main-stop
#   5 behaviour  only for "; @test full": test/vm.sh main, TIMEOUT=300 test/vm.sh run scripts\<Name>-test.ahk,
#                main-stop
#
#   all (default) runs 1-5, stopping at the first failure; validate runs 1-2; load runs 1-4; behaviour runs 1
#   and 5 (the forge's "forge-vm test").
#
# The whole ladder holds the desktop lock once (winvm lock --wait ${FORGE_CHECK_WAIT:-600}; re-entrant when the
# caller already holds it). The VM must be up: this script never starts or stops it.
# Environment (a caller with a time limit lowers both; the forge's forge-vm subcommands have 540 s in all):
#   FORGE_CHECK_WAIT=600      seconds to wait for the desktop lock before answering busy (exit 75)
#   BEHAVIOUR_TIMEOUT=300     seconds the behaviour test (step 5) may run
# Output: the tests' JSON lines and this script's own {"check","pass","detail"} lines, then exactly one last line
#   {"summary":"forge-check","name":"<Name>","pass":1,"failed":null}
#   {"summary":"forge-check","name":"<Name>","pass":0,"failed":"validate|table|load|behaviour|busy"}
# Exit 0 pass, 1 fail, 75 busy (the desktop lock was not obtained). Progress notes go to stderr.
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$ROOT/.." && pwd)
AHK='"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"'
NAME=${1:-}
MODE=${2:-all}

json() { local s=$1; s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\t'/\\t}; s=${s//$'\r'/}; s=${s//$'\n'/\\n}; printf '%s' "$s"; }
summary() { # pass failed-step
  if [ "$1" = 1 ]; then printf '{"summary":"forge-check","name":"%s","pass":1,"failed":null}\n' "$(json "$NAME")"
  else printf '{"summary":"forge-check","name":"%s","pass":0,"failed":"%s"}\n' "$(json "$NAME")" "$2"; fi
}
check() { printf '{"check":"%s","pass":%d,"detail":"%s"}\n' "$(json "$1")" "$2" "$(json "${3:-}")"; }
note() { echo "forge-check: $*" >&2; }
fail() { summary 0 "$1"; exit 1; }

if ! [[ $NAME =~ ^[A-Z][A-Za-z0-9]{2,39}$ ]]; then
  check "the name is a script name (^[A-Z][A-Za-z0-9]{2,39}\$)" 0 "$NAME"; fail validate
fi
case $MODE in all|validate|load|behaviour) ;; *) echo "usage: bash test/forge-check.sh <Name> [all|validate|load|behaviour]" >&2; exit 2;; esac

# ---------------------------------------------------------------- the lock (once, for every step)
if [ -z "${FORGE_CHECK_LOCKED:-}" ]; then
  seen=$(mktemp)
  FORGE_CHECK_LOCKED=1 winvm lock --wait "${FORGE_CHECK_WAIT:-600}" -- bash "${BASH_SOURCE[0]}" "$NAME" "$MODE" | tee "$seen"
  rc=${PIPESTATUS[0]}
  last=$(tail -n1 "$seen"); rm -f "$seen"
  case $rc in
    0) exit 0 ;;
    1) if [[ $last != '{"summary":"forge-check"'* ]]; then       # winvm lock failed on its own (its die): keep the contract
         check "the desktop lock (winvm lock)" 0 "winvm lock exited 1 before the ladder printed its summary"
         summary 0 validate
       fi
       exit 1 ;;
    75)  check "the desktop lock (winvm lock --wait ${FORGE_CHECK_WAIT:-600})" 0 "another test held the VM desktop"
         summary 0 busy; exit 75 ;;
    *)   check "the desktop lock (winvm lock)" 0 "winvm lock exit $rc (is the VM up? winvm up)"
         summary 0 validate; exit 1 ;;
  esac
fi

# ---------------------------------------------------------------- in the lock
SCRIPT="$REPO/scripts/$NAME.ahk"
TEST="$ROOT/scripts/$NAME-test.ahk"
if [ ! -f "$SCRIPT" ]; then check "scripts/$NAME.ahk exists" 0 "no such file"; fail validate; fi
level=$(sed -n '4{s/\r$//;p}' "$SCRIPT")
full=0
[[ $level == "; @test full" ]] && full=1

# first line of a command's output that names a problem: AutoHotkey's "==>" line, else the first non-empty one
first_error() { local l; l=$(grep -m1 '==>' <<<"$1" || true); [ -n "$l" ] || l=$(grep -m1 -v '^[[:space:]]*$' <<<"$1" || true); printf '%s' "${l%$'\r'}"; }

# 1 sync
note "sync"
if ! out=$(bash "$ROOT/vm.sh" sync 2>&1); then check "sync the checkout to the VM (test/vm.sh sync)" 0 "$(first_error "$out")"; fail validate; fi

if [ "$MODE" != behaviour ]; then
  # 2 validate. Through a wrapper that sends AutoHotkey's load-time warnings (a variable or function that is
  # never assigned, unreachable code) to stdout: by default they are a message box, which would hang the check.
  # A warning fails the check as an error does: the real start would show that box on Dan's PC.
  note "validate"
  wrap=$(mktemp -d)
  printf '#Warn VarUnset, StdOut\r\n#Warn Unreachable, StdOut\r\n#Include C:\\ahk-gordon\\\r\n#Include main.ahk\r\n' >"$wrap/validate-main.ahk"
  printf '#Warn VarUnset, StdOut\r\n#Warn Unreachable, StdOut\r\n#Include C:\\ahk-gordon\\test\\scripts\\\r\n#Include %s-test.ahk\r\n' "$NAME" >"$wrap/validate-test.ahk"
  out=$(winvm push "$wrap/validate-main.ahk" 'C:/ahk-gordon/run/validate-main.ahk' 2>&1 && winvm push "$wrap/validate-test.ahk" 'C:/ahk-gordon/run/validate-test.ahk' 2>&1); rc=$?
  rm -rf "$wrap"
  if [ $rc != 0 ]; then check "validate: push the wrappers" 0 "$(first_error "$out")"; fail validate; fi
  validate() { # what wrapper
    local out rc
    out=$(winvm gui --timeout 60 "$AHK /ErrorStdOut /Validate C:\\ahk-gordon\\run\\$2" 2>&1); rc=$?
    [ $rc != 0 ] || ! grep -q '==>' <<<"$out" || rc=1
    check "validate: AutoHotkey accepts $1 (/Validate, no error, no warning)" $((rc == 0)) "$( [ $rc = 0 ] || first_error "$out")"
    return $rc
  }
  validate main.ahk validate-main.ahk || fail validate
  if [ -f "$TEST" ]; then
    validate "test/scripts/$NAME-test.ahk" validate-test.ahk || fail validate
  elif [ $full = 1 ]; then
    check "validate: a script marked @test full has test/scripts/$NAME-test.ahk" 0 "no such file"; fail validate
  fi
  [ "$MODE" != validate ] || { summary 1; exit 0; }

  # 3 table
  note "table"
  out=$(winvm gui --timeout 120 "$AHK /ErrorStdOut C:\\ahk-gordon\\test\\script-keys-test.ahk" 2>&1); rc=$?
  grep '^{' <<<"$out" | grep -v '"summary"' || true
  if [ $rc != 0 ]; then
    [ -n "$(grep '"pass":0' <<<"$out")" ] || check "table: script-keys-test.ahk ran" 0 "exit $rc: $(first_error "$out")"
    fail table
  fi

  # 4 load
  note "load"
  probe=$(mktemp --suffix=.ahk)
  cat >"$probe" <<'AHK'
#Requires AutoHotkey v2.0
#NoTrayIcon
; forge-check's load probe: watches the running C:\ahk-gordon\main.ahk for 5 s
Out(name, pass, detail) {
    j(s) => StrReplace(StrReplace(StrReplace(StrReplace(s, "\", "\\"), '"', '\"'), "`n", " "), "`r", "")
    FileAppend('{"check":"' j(name) '","pass":' (pass ? 1 : 0) ',"detail":"' j(detail) '"}`n', "*", "UTF-8")
    return pass
}
MainPids() {
    pids := []
    for p in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, CommandLine from Win32_Process where Name like 'AutoHotkey%'")
        if InStr(p.CommandLine, "ahk-gordon\main.ahk")
            pids.Push(p.ProcessId)
    return pids
}
FirstLine(t) {
    for ln in StrSplit(t, "`n", "`r")
        if Trim(ln) != ""
            return Trim(ln)
    return ""
}
errs := "", t0 := A_TickCount
DetectHiddenWindows(false)
while A_TickCount - t0 < 5000 {
    for pid in MainPids()
        for h in WinGetList("ahk_class #32770 ahk_pid " pid) {
            t := ""
            try t := WinGetText(h)
            if errs = ""
                errs := WinGetTitle(h) ": " FirstLine(t)
        }
    Sleep(200)
}
pids := MainPids()
bind := ""
try {
    for line in StrSplit(FileRead("C:\ahk-gordon\out\scripts.jsonl", "UTF-8"), "`n", "`r")
        if InStr(line, '"bind":"script-keys.ahk"')
            bind := line
}
RegExMatch(bind, '"skipped":"(.*)"\}$', &m)
ok := Out("load: main.ahk is still running 5 s after its start", pids.Length > 0, pids.Length " process(es)")
ok := Out("load: no AutoHotkey error window", errs = "", errs) && ok
ok := Out("load: script-keys.ahk was bound with no row skipped (run log)", bind != "" && IsObject(m) && m[1] = ""
    , bind != "" ? bind : "no bind line in C:\ahk-gordon\out\scripts.jsonl: main.ahk never reached ScriptKeysBind") && ok
ExitApp(ok ? 0 : 1)
AHK
  out=$(winvm push "$probe" 'C:/ahk-gordon/run/forge-load-probe.ahk' 2>&1) || { rm -f "$probe"; check "load: push the probe" 0 "$(first_error "$out")"; fail load; }
  rm -f "$probe"
  winvm ssh 'Remove-Item -Force C:\ahk-gordon\out\scripts.jsonl -ErrorAction SilentlyContinue' >/dev/null 2>&1
  if ! out=$(bash "$ROOT/vm.sh" main 2>&1); then
    check "load: start main.ahk (test/vm.sh main)" 0 "$(first_error "$out")"; bash "$ROOT/vm.sh" main-stop >/dev/null 2>&1; fail load
  fi
  out=$(winvm gui --timeout 60 "$AHK /ErrorStdOut C:\\ahk-gordon\\run\\forge-load-probe.ahk" 2>&1); rc=$?
  grep '^{' <<<"$out" || true
  bash "$ROOT/vm.sh" main-stop >/dev/null 2>&1
  if [ $rc != 0 ]; then
    [ -n "$(grep '"pass":0' <<<"$out")" ] || check "load: the probe ran" 0 "exit $rc: $(first_error "$out")"
    fail load
  fi
  [ "$MODE" != load ] || { summary 1; exit 0; }
fi

# 5 behaviour
if [ $full = 1 ]; then
  note "behaviour"
  if [ ! -f "$TEST" ]; then check "behaviour: test/scripts/$NAME-test.ahk exists" 0 "no such file"; fail behaviour; fi
  if ! out=$(bash "$ROOT/vm.sh" main 2>&1); then
    check "behaviour: start main.ahk (test/vm.sh main)" 0 "$(first_error "$out")"; bash "$ROOT/vm.sh" main-stop >/dev/null 2>&1; fail behaviour
  fi
  out=$(TIMEOUT=${BEHAVIOUR_TIMEOUT:-300} bash "$ROOT/vm.sh" run "scripts\\$NAME-test.ahk" 2>&1); rc=$?
  grep '^{' <<<"$out" | grep -v '"summary"' || true
  bash "$ROOT/vm.sh" main-stop >/dev/null 2>&1
  if [ $rc != 0 ]; then
    [ -n "$(grep '"pass":0' <<<"$out")" ] || check "behaviour: test/scripts/$NAME-test.ahk ran" 0 "exit $rc$( [ $rc = 124 ] && echo ' (timeout)'): $(first_error "$out")"
    fail behaviour
  fi
elif [ "$MODE" = behaviour ]; then
  note "behaviour: none ($level)"
fi
summary 1
exit 0
