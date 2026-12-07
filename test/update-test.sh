#!/usr/bin/env bash
# test/update-test.sh -- the Update action (lib\update.ahk, Ctrl+Shift+F24) on the Windows VM, end to end, with a
# real git clone and a real remote. Run it from a checkout; it tests that checkout's last commit (HEAD).
#
#   bash test/update-test.sh              the cases below on HEAD and five made-up commits on top of it
#   bash test/update-test.sh <base-sha>   the real history: a clone at <base-sha> updates to HEAD, then every
#                                         Script_* added since <base-sha> is pressed and must run
#
# On the VM: C:\ahk-update\remote.git (a bare repo: "GitHub") and C:\ahk-update\clone (Dan's PC's clone).
# C:\ahk-gordon's main.ahk is stopped first; the clone's main.ahk runs with AHK_UPDATE_LOG and AHK_SCRIPT_LOG
# (C:\ahk-update\out\) and the test presses Ctrl+Shift+F24 as a keyboard would (SendLevel 1). Cases:
#   a  up to date: nothing changes, "uptodate"
#   b  a commit adding a script: fast-forward, restart, "updated" (after the new instance started cleanly),
#      the new script's chord runs
#   c  an uncommitted edit of hotkeys.ahk and a commit that does not touch it: updated, the edit kept
#   d  a commit that touches hotkeys.ahk while it has the edit: refused, HEAD unchanged, the message names it
#   e  a commit whose main.ahk passes /Validate but throws in its auto-execute section: the new instance puts
#      the old commit back (git reset --keep) and restarts it; HEAD is the old commit, the old main.ahk runs
#      and its keys still work, the message says the update was undone
#   e2 a commit that throws at the top of lib\snap.ahk, before every include except lib\update.ahk (the first
#      include, which arms the restart guard): undone like e
#   f  a commit /Validate refuses: undone before any restart, HEAD unchanged, the old keys still work
#   g  the same syntax error with the check skipped (AHK_UPDATE_VALIDATE=0, tests only): the new instance shows
#      AutoHotkey's error box, the old instance's alive timer closes it and runs git reset --keep, keeps running
# Holds the desktop lock for the whole run (re-entrant). The VM must be up. Output: one JSON line per check,
# then {"summary":"update-test","checks":N,"fails":M,"pass":0|1}. Exit 0 pass, 1 fail, 75 busy.
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$ROOT/.." && pwd)
AHK='"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"'
GIT='& "C:\Program Files\Git\cmd\git.exe"'
BASE=${1:-}

if [ -z "${UPDATE_TEST_LOCKED:-}" ]; then
  UPDATE_TEST_LOCKED=1 winvm lock --wait "${UPDATE_TEST_WAIT:-600}" -- bash "${BASH_SOURCE[0]}" "$@"
  rc=$?
  [ $rc != 75 ] || echo '{"summary":"update-test","checks":0,"fails":1,"pass":0,"busy":1}'
  exit $rc
fi

CHECKS=0 FAILS=0
json() { local s=$1; s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\t'/\\t}; s=${s//$'\r'/}; s=${s//$'\n'/\\n}; printf '%s' "$s"; }
check() { # name pass(0/1) detail
  CHECKS=$((CHECKS + 1)); [ "$2" = 1 ] || FAILS=$((FAILS + 1))
  printf '{"check":"%s","pass":%d,"detail":"%s"}\n' "$(json "$1")" "$2" "$(json "${3:-}")"
}
note() { echo "update-test: $*" >&2; }
finish() {
  printf '{"summary":"update-test","checks":%d,"fails":%d,"pass":%d}\n' $CHECKS $FAILS $((FAILS == 0 && CHECKS > 0))
  [ $FAILS = 0 ] && [ $CHECKS -gt 0 ]; exit $?
}
vm() { winvm ssh "$1" 2>&1 | tr -d '\r'; }

HEAD=$(git -C "$REPO" rev-parse HEAD)
[ -z "$(git -C "$REPO" status --porcelain --untracked-files=no)" ] || note "the checkout has uncommitted changes: this tests HEAD ($HEAD) without them"
if [ -n "$BASE" ]; then
  BASE=$(git -C "$REPO" rev-parse --verify --quiet "$BASE^{commit}") || { check "base-sha is a commit of this checkout" 0 "${1}"; finish; }
  git -C "$REPO" merge-base --is-ancestor "$BASE" "$HEAD" || { check "base-sha is an ancestor of HEAD" 0 "$BASE"; finish; }
fi

TMP=$(mktemp -d)
cleanup() {
  winvm ssh 'Get-CimInstance Win32_Process | ? { $_.Name -like "AutoHotkey*" -and $_.CommandLine -match "ahk-update\\clone\\main\.ahk" } | % { Stop-Process -Id $_.ProcessId -Force }' >/dev/null 2>&1 || true
  winvm gui --timeout 30 "$AHK C:\\ahk-update\\look.ahk close" >/dev/null 2>&1 || true
  [ -n "${UPDATE_TEST_KEEP:-}" ] || winvm ssh 'Remove-Item -Recurse -Force C:\ahk-update -ErrorAction SilentlyContinue' >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT

# ---------------------------------------------------------------- host: the remote and the made-up commits
note "building the remote"
git init --quiet --bare "$TMP/remote.git"
git -C "$TMP/remote.git" symbolic-ref HEAD refs/heads/main
git -C "$REPO" push --quiet "$TMP/remote.git" "$HEAD:refs/heads/main"

# the pool of script chords (scripts/README.md) and the first ones free at HEAD
norm() { local m=${1%F*} out=""; for c in '^' '!' '+' '#'; do [[ $m == *"$c"* ]] && out+=$c; done; printf '%sF%s' "$out" "${1##*F}"; }
taken=$( { git -C "$REPO" show "$HEAD:script-keys.ahk" 2>/dev/null; git -C "$REPO" show "$HEAD:keyboard-keys.ahk"; git -C "$REPO" show "$HEAD:hotkeys.ahk"; } \
  | grep -oE '[\^!+#]{1,4}F(1[3-9]|2[0-4])\b' | while read -r c; do norm "$c"; echo; done | sort -u)
FREE=()
for m in '^+#' '!+#' '^#' '!#'; do for n in $(seq 13 24); do c="${m}F$n"; grep -qxF "$c" <<<"$taken" || FREE+=("$c"); done; done

if [ -z "$BASE" ]; then
  [ ${#FREE[@]} -ge 2 ] || { check "two free script chords for the probe scripts" 0 "${#FREE[@]} free"; finish; }
  P1=${FREE[0]} P2=${FREE[1]}
  git clone --quiet "$TMP/remote.git" "$TMP/work"
  W="$TMP/work"
  commit() { git -C "$W" add -A && git -C "$W" -c user.name=update-test -c user.email=update-test@invalid commit --quiet -m "$1" && git -C "$W" tag "$2"; }
  add_script() { # Name chord
    printf '; @label %s\n; @description A probe of test/update-test.sh.\n; @request (update-test)\n; @test none: a probe of test/update-test.sh\n\nScript_%s(*) {\n    static runs := 0\n    runs++\n}\n' "$1" "$1" >"$W/scripts/$1.ahk"
    INC="#Include %A_LineFile%\\..\\scripts\\$1.ahk" ROW="    [\"$2\", Script_$1]," \
      awk '{ l[NR] = $0 } /^#Include / { li = NR } /^\]$/ { ci = NR } END { for (i = 1; i <= NR; i++) { if (i == ci) print ENVIRON["ROW"]; print l[i]; if (i == li) print ENVIRON["INC"] } }' \
      "$W/script-keys.ahk" >"$W/script-keys.ahk.new" && mv "$W/script-keys.ahk.new" "$W/script-keys.ahk"
  }
  add_script UpdateProbe "$P1";    commit "Add script: Update Probe" t1
  add_script UpdateProbeTwo "$P2"; commit "Add script: Update Probe Two" t2
  printf '; update-test: a commit that touches hotkeys.ahk\n' >>"$W/hotkeys.ahk";  commit "Touch hotkeys.ahk" t3
  printf 'throw Error("update-test: this version breaks at start on purpose")\n' >>"$W/main.ahk"; commit "Break the start" t4
  printf 'this line is not AutoHotkey ((\n' >>"$W/main.ahk"; commit "Break the syntax" t5
  git -C "$W" checkout --quiet --detach t2                   # t6: a start that throws before the other includes
  { printf '%s\n' "$(sed -n 1p "$W/lib/snap.ahk")"; printf 'if A_ScriptName = "main.ahk"\n    throw Error("update-test: this version breaks before its includes")\n'; sed -n '2,$p' "$W/lib/snap.ahk"; } >"$W/lib/snap.ahk.new" \
    && mv "$W/lib/snap.ahk.new" "$W/lib/snap.ahk"
  commit "Break the start early" t6
  git -C "$W" push --quiet origin t1 t2 t3 t4 t5 t6
  declare -A SHA
  for t in t1 t2 t3 t4 t5 t6; do SHA[$t]=$(git -C "$W" rev-parse "$t"); done
fi

# ---------------------------------------------------------------- VM: the remote, the clone, the helpers
note "setting up C:\\ahk-update on the VM"
bash "$ROOT/vm.sh" main-stop >/dev/null 2>&1 || true
winvm ssh 'Get-CimInstance Win32_Process | ? { $_.Name -like "AutoHotkey*" -and $_.CommandLine -match "ahk-update\\clone\\main\.ahk" } | % { Stop-Process -Id $_.ProcessId -Force }; Remove-Item -Recurse -Force C:\ahk-update -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force C:\ahk-update\out | Out-Null' >/dev/null 2>&1
cat >"$TMP/press.ahk" <<'AHK'
#Requires AutoHotkey v2.0
#NoTrayIcon
; press.ahk <chord>: "^+F24" -> SendEvent "^+{F24}" at SendLevel 1, as a keyboard would
if !RegExMatch(A_Args[1], "^([\^!+#]*)(\w+)$", &m)
    ExitApp(2)
SendLevel(1)
SendEvent(m[1] "{" m[2] "}")
ExitApp(0)
AHK
cat >"$TMP/look.ahk" <<'AHK'
#Requires AutoHotkey v2.0
#NoTrayIcon
; look.ahk [close]: {"mains":<clone main.ahk processes>,"dialogs":"<text of each AHK update message box>"}
DetectHiddenWindows(false)
mains := 0
for p in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, CommandLine from Win32_Process where Name like 'AutoHotkey%'")
    if InStr(p.CommandLine, "ahk-update\clone\main.ahk")
        mains++
text := ""
for h in WinGetList("AHK update ahk_class #32770") {
    t := ""
    try t := WinGetText(h)
    text .= RegExReplace(t, "\s+", " ") " | "
    if A_Args.Length && A_Args[1] = "close"
        try WinClose(h)
}
for h in WinGetList("ahk_class #32770") {                  ; AutoHotkey's own error boxes of the clone's main.ahk
    t := WinGetTitle(h)
    if t = "main.ahk" {
        text .= "ERRORBOX " RegExReplace(WinGetText(h), "\s+", " ") " | "
        if A_Args.Length && A_Args[1] = "close"
            try WinClose(h)
    }
}
j(s) => StrReplace(StrReplace(s, "\", "\\"), '"', '\"')
FileAppend('{"mains":' mains ',"dialogs":"' j(text) '"}`n', "*", "UTF-8")
ExitApp(0)
AHK
winvm push "$TMP/press.ahk" 'C:/ahk-update/press.ahk' >/dev/null && winvm push "$TMP/look.ahk" 'C:/ahk-update/look.ahk' >/dev/null \
  && winvm push "$TMP/remote.git" 'C:/ahk-update/' >/dev/null || { check "set up C:\\ahk-update on the VM" 0 "winvm push failed"; finish; }
start_sha=$HEAD; [ -z "$BASE" ] || start_sha=$BASE
out=$(vm "$GIT clone --quiet C:\\ahk-update\\remote.git C:\\ahk-update\\clone 2>&1; $GIT -C C:\\ahk-update\\clone reset --quiet --hard $start_sha 2>&1; $GIT -C C:\\ahk-update\\clone rev-parse HEAD")
check "set up: the clone on the VM is at the start commit, on main" $([[ $out == *"$start_sha"* ]] && echo 1 || echo 0) "$out"

vhead() { vm "$GIT -C C:\\ahk-update\\clone rev-parse HEAD" | tail -n1; }
set_remote() { vm "$GIT -C C:\\ahk-update\\remote.git update-ref refs/heads/main $1" >/dev/null; }
press() { winvm gui --timeout 30 "$AHK C:\\ahk-update\\press.ahk \"$1\"" >/dev/null 2>&1; }
look() { winvm gui --timeout 30 "$AHK C:\\ahk-update\\look.ahk ${1:-}" 2>/dev/null | tr -d '\r' | grep -a '^{' | tail -n1; }
ulog() { vm 'Get-Content C:\ahk-update\out\update.jsonl -ErrorAction SilentlyContinue'; }
slog() { vm 'Get-Content C:\ahk-update\out\scripts.jsonl -ErrorAction SilentlyContinue'; }
start_main() { # [extra "set X=Y&& " prefix]
  winvm gui --detach "${1:-}set AHK_UPDATE_LOG=C:\\ahk-update\\out\\update.jsonl&& set AHK_SCRIPT_LOG=C:\\ahk-update\\out\\scripts.jsonl&& $AHK C:\\ahk-update\\clone\\main.ahk" >/dev/null 2>&1
  sleep 3
}
ulines() { ulog | grep -ac '^{'; }
# press Ctrl+Shift+F24, then wait (at most $1 s) for the next update-log line; prints it
update() {
  local n deadline=$((SECONDS + ${1:-90})) l
  n=$(( $(ulines) + 1 ))
  press '^+F24'
  while [ $SECONDS -lt $deadline ]; do
    l=$(ulog | grep -a '^{' | sed -n "${n}p")
    [ -n "$l" ] && { printf '%s' "$l"; return 0; }
    sleep 2
  done
  return 1
}
# wait (at most $2 s) until look's output matches the regex $1; prints the last output
wait_look() {
  local re=$1 deadline=$((SECONDS + ${2:-30})) l=""
  while [ $SECONDS -lt $deadline ]; do
    l=$(look); [[ $l =~ $re ]] && { printf '%s' "$l"; return 0; }
    sleep 1
  done
  printf '%s' "$l"; return 1
}
# press a script's chord; check (at most 15 s) for a new run-log line of that script
ran() { # Name chord what
  local before after deadline
  before=$(slog | grep -c "\"script\":\"$1\"")
  press "$2"
  deadline=$((SECONDS + 15))
  while [ $SECONDS -lt $deadline ]; do
    after=$(slog | grep -c "\"script\":\"$1\"")
    [ "$after" -gt "$before" ] && break
    sleep 1
  done
  check "$3" $([ "$after" -gt "$before" ] && echo 1 || echo 0) "$(slog | grep "\"script\":\"$1\"" | tail -n1)"
}
short() { printf '%s' "${1:0:7}"; }
is() { [[ $1 =~ $2 ]] && echo 1 || echo 0; }

start_main
l=$(look); check "start: the clone's main.ahk runs" $(is "$l" '"mains":1,') "$l"

if [ -n "$BASE" ]; then
  # ---------------------------------------------------------------- the real history: base -> HEAD
  l=$(update 120); check "update from $(short "$BASE") to $(short "$HEAD"): updated" $(is "$l" "\"update\":\"updated\",\"from\":\"$BASE\",\"to\":\"$HEAD\"") "$l"
  h=$(vhead); check "the clone is at HEAD" $([ "$h" = "$HEAD" ] && echo 1 || echo 0) "$h"
  l=$(look); check "after the restart one main.ahk runs, no message or error box" $(is "$l" '"mains":1,"dialogs":""') "$l"
  added=$(git -C "$REPO" diff --name-only --diff-filter=A "$BASE" "$HEAD" -- 'scripts/*.ahk' | sed -n 's#^scripts/\([A-Z][A-Za-z0-9]*\)\.ahk$#\1#p')
  [ -n "$added" ] || note "no script was added between $(short "$BASE") and $(short "$HEAD")"
  for name in $added; do
    chord=$(git -C "$REPO" show "$HEAD:script-keys.ahk" | tr -d '\r' | sed -n "s/^    \[\"\([^\"]*\)\", Script_$name\],\$/\1/p")
    if [ -z "$chord" ]; then check "Script_$name has a row in script-keys.ahk" 0 ""; continue; fi
    ran "$name" "$chord" "the added script $name runs on its chord $chord"
  done
  l=$(update 60); check "pressed again: already up to date" $(is "$l" '"update":"uptodate"') "$l"
  finish
fi

# ---------------------------------------------------------------- a: up to date
note "a: up to date"
l=$(update 60); check "a: up to date: uptodate, from = to = HEAD" $(is "$l" "\"update\":\"uptodate\",\"from\":\"$HEAD\",\"to\":\"$HEAD\"") "$l"

# ---------------------------------------------------------------- b: a new script
note "b: a commit adding a script"
set_remote "${SHA[t1]}"
l=$(update 120); check "b: a commit adding a script: updated (logged by the new instance after a clean start)" $(is "$l" "\"update\":\"updated\",\"from\":\"$HEAD\",\"to\":\"${SHA[t1]}\"") "$l"
h=$(vhead); check "b: the clone is at the new commit" $([ "$h" = "${SHA[t1]}" ] && echo 1 || echo 0) "$h"
out=$(vm 'Test-Path C:\ahk-update\clone\update.last'); check "b: update.last is gone after the clean start" $(is "$out" 'False') "$out"
l=$(look); check "b: one main.ahk runs, no message box" $(is "$l" '"mains":1,"dialogs":""') "$l"
ran UpdateProbe "$P1" "b: the new script's chord ($P1) runs Script_UpdateProbe"

# ---------------------------------------------------------------- c: a local edit the update does not touch
note "c: an uncommitted hotkeys.ahk edit kept"
look close >/dev/null                                  # a box a failed case left up would hold the update key
vm 'Add-Content -Path C:\ahk-update\clone\hotkeys.ahk -Value "; update-test: a local edit"' >/dev/null
set_remote "${SHA[t2]}"
l=$(update 120); check "c: with hotkeys.ahk edited, a commit that does not touch it: updated" $(is "$l" "\"update\":\"updated\",\"from\":\"${SHA[t1]}\",\"to\":\"${SHA[t2]}\"") "$l"
h=$(vhead); check "c: the clone is at the new commit" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
out=$(vm 'Select-String -SimpleMatch -Quiet -Path C:\ahk-update\clone\hotkeys.ahk -Pattern "update-test: a local edit"'); check "c: the local edit of hotkeys.ahk is kept" $(is "$out" 'True') "$out"
ran UpdateProbeTwo "$P2" "c: the second new script's chord ($P2) runs"

# ---------------------------------------------------------------- d: a local edit in the way
note "d: a clashing edit refused"
look close >/dev/null                                  # a box a failed case left up would hold the update key
set_remote "${SHA[t3]}"
l=$(update 60); check "d: a commit touching the edited hotkeys.ahk: failed, naming hotkeys.ahk" $(is "$l" "\"update\":\"failed\",\"from\":\"${SHA[t2]}\",\"to\":\"${SHA[t3]}\",\"reason\":\"local changes: hotkeys.ahk\"") "$l"
h=$(vhead); check "d: HEAD unchanged" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
l=$(wait_look 'clash with the update' 15); check "d: the message box says the local changes clash" $(is "$l" 'Your local changes to hotkeys\.ahk clash with the update, so nothing changed') "$l"
look close >/dev/null
out=$(vm 'Select-String -SimpleMatch -Quiet -Path C:\ahk-update\clone\hotkeys.ahk -Pattern "update-test: a local edit"'); check "d: the local edit is still there" $(is "$out" 'True') "$out"

# ---------------------------------------------------------------- e: a version that throws at start
note "e: a commit that throws in its auto-execute section"
look close >/dev/null                                  # a box a failed case left up would hold the update key
vm "$GIT -C C:\\ahk-update\\clone checkout -- hotkeys.ahk" >/dev/null
set_remote "${SHA[t4]}"
out=$(vm "$GIT -C C:\\ahk-update\\remote.git show main:main.ahk" | grep -c 'breaks at start on purpose'); check "e: the broken commit's main.ahk throws at the end of its auto-execute section" $([ "$out" = 1 ] && echo 1 || echo 0) "$out"
l=$(update 120); check "e: failed: the new version does not load, undone (logged by the new instance)" $(is "$l" "\"update\":\"failed\",\"from\":\"${SHA[t2]}\",\"to\":\"${SHA[t4]}\",\"reason\":\"the new version does not load \\(update-test: this version breaks at start on purpose\\); undone\"") "$l"
l=$(wait_look '"mains":1,.*does not load' 30); check "e: the old version runs again and says the update was undone, still on the old commit" $(is "$l" "\"mains\":1,.*The new version does not load \\(update-test: this version breaks at start on purpose\\), so the update was undone\\. Still on $(short "${SHA[t2]}")\\.") "$l"
look close >/dev/null
h=$(vhead); check "e: HEAD is the old commit again (git reset --keep)" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
out=$(vm "$GIT -C C:\\ahk-update\\clone status --porcelain --untracked-files=no"); check "e: no file of the clone is left changed" $([ -z "$out" ] && echo 1 || echo 0) "$out"
out=$(vm 'Test-Path C:\ahk-update\clone\update.last'); check "e: update.last is gone" $(is "$out" 'False') "$out"
ran UpdateProbe "$P1" "e: the old hotkeys still work ($P1 runs Script_UpdateProbe)"

# ---------------------------------------------------------------- e2: a version that throws before its other includes
note "e2: a commit that throws at the top of lib/snap.ahk"
look close >/dev/null
set_remote "${SHA[t6]}"
out=$(vm "$GIT -C C:\\ahk-update\\remote.git show main:lib/snap.ahk" | grep -c 'breaks before its includes'); check "e2: the broken commit throws at the top of lib\\snap.ahk" $([ "$out" = 1 ] && echo 1 || echo 0) "$out"
l=$(update 120); check "e2: failed: the new version does not load, undone by the guard lib\\update.ahk arms first" $(is "$l" "\"update\":\"failed\",\"from\":\"${SHA[t2]}\",\"to\":\"${SHA[t6]}\",\"reason\":\"the new version does not load \\(update-test: this version breaks before its includes\\); undone\"") "$l"
l=$(wait_look '"mains":1,.*does not load' 30); check "e2: the old version runs again and says the update was undone" $(is "$l" "\"mains\":1,.*The new version does not load \\(update-test: this version breaks before its includes\\), so the update was undone\\. Still on $(short "${SHA[t2]}")\\.") "$l"
look close >/dev/null
h=$(vhead); check "e2: HEAD is the old commit again" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
out=$(vm 'Test-Path C:\ahk-update\clone\update.last'); check "e2: update.last is gone" $(is "$out" 'False') "$out"
ran UpdateProbe "$P1" "e2: the old hotkeys still work ($P1 runs Script_UpdateProbe)"

# ---------------------------------------------------------------- f: a version /Validate refuses
note "f: a commit /Validate refuses"
look close >/dev/null                                  # a box a failed case left up would hold the update key
set_remote "${SHA[t5]}"
l=$(update 120); check "f: a commit with a syntax error: failed, undone before any restart" $(is "$l" "\"update\":\"failed\",\"from\":\"${SHA[t2]}\",\"to\":\"${SHA[t5]}\",\"reason\":\"the new version does not load \\(main\\.ahk \\([0-9]+\\): .*\\); undone\"") "$l"
l=$(wait_look 'does not load' 15); check "f: the message box says the update was undone" $(is "$l" "\"mains\":1,.*The new version does not load \\(main\\.ahk .*, so the update was undone\\. Still on $(short "${SHA[t2]}")\\.") "$l"
look close >/dev/null
h=$(vhead); check "f: HEAD unchanged" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
ran UpdateProbeTwo "$P2" "f: the old hotkeys still work ($P2 runs Script_UpdateProbeTwo)"

# ---------------------------------------------------------------- g: the same syntax error, /Validate skipped: the old instance's alive timer
note "g: a syntax error with the check skipped"
look close >/dev/null
winvm ssh 'Get-CimInstance Win32_Process | ? { $_.Name -like "AutoHotkey*" -and $_.CommandLine -match "ahk-update\\clone\\main\.ahk" } | % { Stop-Process -Id $_.ProcessId -Force }' >/dev/null 2>&1
sleep 1
start_main "set AHK_UPDATE_VALIDATE=0&& "
l=$(look); check "g: start: the clone's main.ahk runs (AHK_UPDATE_VALIDATE=0)" $(is "$l" '"mains":1,') "$l"
set_remote "${SHA[t5]}"
l=$(update 120); check "g: a commit with a syntax error and no /Validate: failed, undone by the old instance" $(is "$l" "\"update\":\"failed\",\"from\":\"${SHA[t2]}\",\"to\":\"${SHA[t5]}\",\"reason\":\"the new version does not load \\(.*\\); undone\"") "$l"
l=$(wait_look '"mains":1,.*does not load' 30); check "g: one main.ahk runs (the new instance was closed) and the message says the update was undone" $(is "$l" "\"mains\":1,.*so the update was undone\\. Still on $(short "${SHA[t2]}")\\.") "$l"
look close >/dev/null
sleep 2
l=$(look); check "g: no error box of the new instance is left, still one main.ahk" $(is "$l" '"mains":1,"dialogs":""') "$l"
h=$(vhead); check "g: HEAD is the old commit" $([ "$h" = "${SHA[t2]}" ] && echo 1 || echo 0) "$h"
out=$(vm "$GIT -C C:\\ahk-update\\clone status --porcelain --untracked-files=no"); check "g: no file of the clone is left changed" $([ -z "$out" ] && echo 1 || echo 0) "$out"
ran UpdateProbeTwo "$P2" "g: the old instance kept running: its keys work ($P2 runs Script_UpdateProbeTwo)"

finish
