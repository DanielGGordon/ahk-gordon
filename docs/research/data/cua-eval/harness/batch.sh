#!/usr/bin/env bash
# batch.sh -- every scored run: 5 tasks x 3 runs x 2 models, models alternating; a failed reset is retried once.
S=$(cd "$(dirname "$0")" && pwd); cd "$S"
for task in t1 t2 t3 t4 t5; do
  for n in 1 2 3; do
    for model in deepseek astra; do
      [ -s "runs/$model-$task-$n/judge.json" ] && grep -q '"pass"' "runs/$model-$task-$n/judge.json" && continue
      for try in 1 2; do
        winvm lock --wait 900 -- ./run-one.sh "$model" "$task" "$n" && break
        echo "retry $model $task $n"; sleep 5
      done
    done
  done
done
echo BATCH DONE
