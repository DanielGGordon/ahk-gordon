#!/usr/bin/env bash
# run-one.sh <astra|deepseek> <t1..t5> <n> -- one run: reset the desktop, let the model work, judge the final state.
# Run it under `winvm lock` (run.sh does). Results in runs/<model>-<task>-<n>/.
set -uo pipefail
S=$(cd "$(dirname "$0")" && pwd)
model=$1 task=$2 n=$3
RUN="$S/runs/$model-$task-$n"; rm -rf "$RUN"; mkdir -p "$RUN/out"
AHK='"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"'
cp "$S/vm" "$RUN/vm"; echo "$task" > "$RUN/.task"
tasktext=$(awk -F'\t' -v t="$task" '$1==t{print $2}' "$S/tasks.tsv")
python3 -I -c 'import sys; b=open(sys.argv[1]).read(); open(sys.argv[3],"w").write(b.replace("{TASK}", sys.argv[2]))' "$S/prompt-base.md" "$tasktext" "$RUN/prompt.md"
"$S/reset.sh" "$task" > "$RUN/reset.log" 2>&1 || { echo "reset failed: $(tail -2 "$RUN/reset.log")"; echo '{"invalid":"reset"}' > "$RUN/meta.json"; exit 3; }
winvm screenshot "$RUN/start.png" >/dev/null
t0=$(date +%s.%N)
case $model in
  astra)
    MODEL_RUN_TIMEOUT=1200 MODEL_RUN_EFFORT=medium bash ~/dotfiles/claude/bin/model-run.sh gpt-6-astra "$RUN/prompt.md" "$RUN" > "$RUN/agent.log" 2>&1
    rc=$? ;;
  deepseek)
    port=18431
    python3 -I "$S/orproxy.py" "$port" "$RUN/proxy.jsonl" & pp=$!
    sleep 0.5
    # Same codex flags as model-run.sh's run_codex (bin/model-run.sh), plus the provider, given on the command
    # line only (nothing is written to ~/.codex). Dan approved this raw call for the DeepSeek arm, 2026-12-30.
    OPENROUTER_API_KEY=$(tr -d '\r\n ' < "$S/secrets/openrouter.key") timeout -k 15 1200 \
      codex exec --dangerously-bypass-approvals-and-sandbox -C "$RUN" -m deepseek/deepseek-v4.1-flash-1214 \
      -c 'model_reasoning_effort="medium"' -c 'model_provider="orproxy"' \
      -c "model_providers.orproxy={name=\"OpenRouter via local proxy\",base_url=\"http://127.0.0.1:$port/api/v1\",env_key=\"OPENROUTER_API_KEY\",wire_api=\"responses\"}" \
      "$(cat "$RUN/prompt.md")" </dev/null > "$RUN/agent.log" 2>&1
    rc=$?
    kill $pp 2>/dev/null; wait $pp 2>/dev/null ;;
  *) echo "bad model"; exit 2 ;;
esac
t1=$(date +%s.%N)
sleep 1
winvm screenshot "$RUN/final.png" >/dev/null
winvm gui --timeout 60 "$AHK /ErrorStdOut C:\\ahk-gordon\\eval\\judge.ahk $task" > "$RUN/judge.json" 2>&1
winvm pull 'C:/ahk-gordon/out/.' "$RUN/out" >/dev/null 2>&1 || true
winvm pull 'C:/ahk-gordon/eval/out/dialog.txt' "$RUN/out/dialog.txt" >/dev/null 2>&1 || true
python3 -I -c 'import json,sys; json.dump({"model":sys.argv[1],"task":sys.argv[2],"n":int(sys.argv[3]),"start":float(sys.argv[4]),"end":float(sys.argv[5]),"wall":round(float(sys.argv[5])-float(sys.argv[4]),1),"agent_rc":int(sys.argv[6])}, open(sys.argv[7],"w"))' "$model" "$task" "$n" "$t0" "$t1" "$rc" "$RUN/meta.json"
echo "$model $task $n rc=$rc wall=$(python3 -c "print(round($t1-$t0))")s steps=$(wc -l < "$RUN/steps.jsonl" 2>/dev/null || echo 0) judge=$(grep -o '"pass":[01]' "$RUN/judge.json")"
