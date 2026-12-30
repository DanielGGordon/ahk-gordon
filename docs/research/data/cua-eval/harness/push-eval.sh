#!/usr/bin/env bash
# copy the harness's VM scripts to C:\ahk-gordon\eval (the ahk-gordon checkout itself goes up with test/vm.sh sync)
set -euo pipefail
S=$(cd "$(dirname "$0")" && pwd)
st=$(mktemp -d); mkdir -p "$st/eval/out"; cp "$S"/vmfiles/*.ahk "$st/eval/"; touch "$st/eval/out/.keep"
winvm push "$st/eval" C:/ahk-gordon/ >/dev/null
rm -rf "$st"
