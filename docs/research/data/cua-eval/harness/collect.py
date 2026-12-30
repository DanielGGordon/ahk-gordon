#!/usr/bin/env python3
"""collect.py SCRATCH -- one row per run (runs/*/) into results.jsonl, then a summary per model and per task.
Tokens: the Codex rollout of the run (matched by cwd). DeepSeek cost: OpenRouter's generation record of every call
(authoritative total_cost, provider_name). Astra: ChatGPT seat, no per-call charge."""
import glob, json, os, re, sys, urllib.request, statistics as st
S = sys.argv[1]
KEY = open(os.path.join(S, "secrets/openrouter.key")).read().strip()
ROLL = sorted(glob.glob(os.path.expanduser("~/.codex/sessions/2026/12/*/rollout-*.jsonl")), key=os.path.getmtime)[-400:]
cache_p = os.path.join(S, "gencache.json")
cache = json.load(open(cache_p)) if os.path.exists(cache_p) else {}

def gen(i):
    if i not in cache:
        req = urllib.request.Request(f"https://openrouter.ai/api/v1/generation?id={i}", headers={"Authorization": "Bearer " + KEY})
        for _ in range(3):
            try:
                d = json.load(urllib.request.urlopen(req, timeout=30)).get("data", {})
                cache[i] = {k: d.get(k) for k in ("provider_name", "model", "total_cost", "native_tokens_prompt", "native_tokens_completion", "native_tokens_cached")}
                break
            except Exception:
                import time; time.sleep(2)
    return cache.get(i)

def rollout(run):
    for f in reversed(ROLL):
        with open(f) as fh:
            head = fh.readline()
        if f'"cwd":"{run}"' in head:
            return f

rows = []
for run in sorted(glob.glob(os.path.join(S, "runs/*-t?-[0-9]"))):
    name = os.path.basename(run)
    try:
        meta = json.load(open(os.path.join(run, "meta.json")))
    except Exception:
        continue
    if "invalid" in meta:
        continue
    r = dict(run=name, model=meta["model"], task=meta["task"], n=meta["n"], wall=meta["wall"], agent_rc=meta["agent_rc"])
    try:
        j = json.loads(open(os.path.join(run, "judge.json")).read().strip().splitlines()[-1])
        r.update(passed=j["pass"], near=j["near"], checks=j["checks"])
    except Exception as e:
        r.update(passed=0, near=0, judge_error=str(e))
    steps = [json.loads(l) for l in open(os.path.join(run, "steps.jsonl"))] if os.path.exists(os.path.join(run, "steps.jsonl")) else []
    r["steps"] = len(steps)
    r["actions"] = sum(1 for s in steps if s["cmd"] in ("click", "drag", "key", "type", "scroll"))
    r["screenshots"] = sum(1 for s in steps if s["cmd"] == "screenshot")
    r["done"] = os.path.exists(os.path.join(run, "DONE"))
    r["claim"] = open(os.path.join(run, "DONE")).read().strip() if r["done"] else ""
    r["step_limit"] = any(s["rc"] == 9 for s in steps)
    def jl(name):
        q = os.path.join(run, "out", name)
        return [json.loads(l) for l in open(q) if l.strip()] if os.path.exists(q) else []
    r["picks"] = [e.get("id") for e in jl("picker.jsonl") if e.get("ev") == "pick"]
    r["splits"] = [e.get("split") for e in jl("split.jsonl")]
    r["keys"] = [s["args"][0] for s in steps if s["cmd"] == "key" and s["args"]]
    r["dialog"] = open(os.path.join(run, "out", "dialog.txt")).read().strip() if os.path.exists(os.path.join(run, "out", "dialog.txt")) else ""
    f = rollout(run)
    tok = {}
    if f:
        txt = open(f).read()
        m = re.findall(r'"total_token_usage":(\{[^}]*\})', txt)
        tok = json.loads(m[-1]) if m else {}
        r["viewed"] = len(re.findall(r'view_image', txt)) - (1 if '"name":"view_image"' in txt and False else 0)
        r["viewed"] = len(re.findall(r'"name":"view_image"', txt)) + len(re.findall(r'tools\.view_image\(', txt))
    r.update(tokens_in=tok.get("input_tokens"), tokens_cached=tok.get("cached_input_tokens"), tokens_out=tok.get("output_tokens"))
    if r["model"] == "deepseek":
        ids = [json.loads(l).get("id") for l in open(os.path.join(run, "proxy.jsonl"))] if os.path.exists(os.path.join(run, "proxy.jsonl")) else []
        ids = [i for i in ids if i]
        gs = [gen(i) for i in ids]
        r["calls"] = len(ids)
        r["cost"] = round(sum((g or {}).get("total_cost") or 0 for g in gs), 5)
        r["providers"] = sorted({(g or {}).get("provider_name") or "?" for g in gs})
        r["gen_models"] = sorted({(g or {}).get("model") or "?" for g in gs})
        r["http_errors"] = sum(1 for l in open(os.path.join(run, "proxy.jsonl")) if json.loads(l).get("status", 200) >= 400) if ids or os.path.exists(os.path.join(run, "proxy.jsonl")) else 0
    else:
        r["cost"] = 0.0
    rows.append(r)
json.dump(cache, open(cache_p, "w"))
with open(os.path.join(S, "results.jsonl"), "w") as fh:
    for r in rows:
        fh.write(json.dumps(r) + "\n")

scored = [r for r in rows if r["n"] >= 1]
def summ(rs):
    p = [r for r in rs if r["passed"]]
    mean = lambda xs: round(st.mean(xs), 1) if xs else None
    cost = sum(r["cost"] for r in rs)
    return dict(runs=len(rs), passes=len(p), near=sum(r["near"] for r in rs), steps=mean([r["steps"] for r in rs]), steps_pass=mean([r["steps"] for r in p]),
                wall=mean([r["wall"] for r in rs]), wall_pass=mean([r["wall"] for r in p]), tok_in=mean([r["tokens_in"] or 0 for r in rs]),
                tok_out=mean([r["tokens_out"] or 0 for r in rs]), cost=round(cost, 4), cost_per_pass=round(cost / len(p), 4) if p else None)
for m in ("deepseek", "astra"):
    rs = [r for r in scored if r["model"] == m]
    print(m, json.dumps(summ(rs)))
    for t in ("t1", "t2", "t3", "t4", "t5"):
        print("  ", t, json.dumps(summ([r for r in rs if r["task"] == t])))
for r in scored:
    if not r["passed"]:
        print("FAIL", r["run"], "steps", r["steps"], "done", r["done"], "limit", r["step_limit"], "claim:", r["claim"][:100], "|", "; ".join(f'{c["check"]}: got {c["got"]} want {c["want"]}' for c in r.get("checks", []) if not c["ok"]))
