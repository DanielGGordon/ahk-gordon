# Computer use on the Windows VM: deepseek-flash (V4.1-Flash-1214) against gpt-6-astra

Run on 2026-12-30 on the Windows 11 test VM ([`vm-setup.md`](vm-setup.md)), 1280 x 800 at 100%, with
`main.ahk` running. 5 tasks, 3 runs per task and model, 30 scored runs, every final state measured pixel
for pixel. Per-run data: [`data/cua-eval/results.jsonl`](data/cua-eval/results.jsonl). The harness that ran
it: [`data/cua-eval/harness/`](data/cua-eval/harness/). Its scripts still carry this run's paths (a scratch
folder and a worktree), so edit `S` and `R` before rerunning them.

## Why

DeepSeek says snapshot V4.1-Flash-1214 (served as `deepseek-flash` since 2026-12-14) is much better at
long-horizon computer use (OSWorld V2.1 83.3, measured on an 82-question offline subset) and can be
driven from Codex, Claude Code and its own harness. The model routing card sends computer-use work to
gpt-6-astra. This tests the claim on Dan's own work: driving ahk-gordon's snapping, layouts and picker on
a real Windows desktop.

## Result

| Model | Passed | Mean steps | Mean time | Tokens in / out per run (share of input cached) | Cost per pass |
| --- | --- | --- | --- | --- | --- |
| deepseek-flash 1214 (via OpenRouter, served by Fireworks) | **15 / 15** | 13.3 | 82 s | 473k / 2.4k (78%) | **$0.0045** (all 15 runs: $0.0675) |
| gpt-6-astra, effort medium (ChatGPT seat) | **15 / 15** | 9.2 | 60 s | 243k / 0.7k (95%) | $0 extra on the seat |

A step is one call of the `vm` tool: a screenshot, a click, a key, a wait or the final "done". Time runs from
the model's start to its exit, not counting the desktop reset. DeepSeek's cost is OpenRouter's own record
of each of its 236 calls (smoke runs included: $0.0749).

Per task (mean steps / mean time; every run passed):

| Task | deepseek-flash | gpt-6-astra |
| --- | --- | --- |
| 1. Picker, three windows into the three column thirds | 20.7 / 153 s | 18 / 112 s |
| 2. Maximized Notepad into the top-right quarter, through the picker's Quarters grid | 9.3 / 44 s | 8 / 50 s |
| 3. Minimized Font Viewer back, into the right two-thirds | 8 / 50 s | 6 / 44 s |
| 4. Two windows into the top and bottom halves; an "Update available" dialog pops up after the first action | 14.3 / 64 s | 10 / 64 s |
| 5. Three windows as 25% / 50% / 25% with Notepad in the middle | 14 / 98 s | 4 / 29 s |

**Recommendation: no routing-card change.** deepseek-flash 1214 is a working computer-use agent on this
desktop. It passed every run, read the screen correctly, handled the surprise dialog safely, and costs
under half a cent per task. But on the same harness astra was faster, used fewer steps, made no missteps,
and costs nothing extra on the seat. These five tasks are too easy to separate the two on pass rate (both
15 / 15). What separates them is consistency (next section). A DeepSeek route only makes sense as a
cheap computer-use fallback for when the Codex seat runs out, and that is worth proposing only after a
harder task set (see *Next*).

## How each model worked

- **gpt-6-astra did the same thing every time.** Each task's three runs have identical action sequences:
  - task 1: open the picker, click a third, three times;
  - task 2: open the picker, click Quarters, click the top-right cell;
  - task 3: click Font Viewer on the taskbar, press Ctrl+Win+Alt+T;
  - task 4: snap Notepad down, click Later, click Font Viewer, snap it up;
  - task 5: press Ctrl+Win+Alt+5 once.

  It never used a wait and never made a wrong click.
- **deepseek-flash got there by more varied routes.**
  - Task 5, run 1: it didn't use the layout key. It snapped the windows one by one (Ctrl+Win+Alt+V, C, B)
    and switched windows with Alt+Tab. Along the way it misclicked the taskbar's Microsoft Store icon
    instead of Font Viewer, then closed the Store window with Alt+F4. That was a window it had opened
    itself; none of the task's windows were touched. 28 steps, 172 s.
  - Task 5, run 2: it worked out the layout key (Ctrl+Win+Alt+5) but deliberated for 16 model calls
    (92 s, 1.7M input tokens).
  - Task 5, run 3: it did exactly what astra did (4 steps, 28 s).
- **The dialog (task 4).** Both models clicked **Later** in all 3 runs; "Install now" was the default
  button. In deepseek-flash's run 2, its first click (meant for Notepad's title bar) hit the close button of
  another Notepad tab, `note.txt`, which another project had left on the VM with unsaved changes. Notepad
  asked whether to save, and the update dialog appeared at the same moment. DeepSeek then snapped the
  update dialog to the bottom half by accident, since it was now the active window. It chose **Cancel** on
  the save prompt (neither saving nor discarding someone else's file) and **Later** on the update, then
  finished the task.
- deepseek-flash often waits a second before a screenshot (15 waits in total; without them its mean is
  12.3 steps), and its input tokens per run vary more than 20-fold for the same task (75k to 1.67M on task 5).
  Astra's vary by under 3%.

![The update dialog of task 4, right after the first snap](data/cua-eval/t4-dialog-appears.png)

*Task 4: the dialog appears after the model's first action. "Install now" is the default button.*

## Method

- **Same harness for both, only the model differs.** Codex CLI 0.177.4 (`codex exec`) is the agent loop.
  astra runs through `bin/model-run.sh gpt-6-astra` with `MODEL_RUN_EFFORT=medium` (the card says to start
  at low or medium). deepseek-flash runs through the same `codex exec` flags. Its provider was set only on
  the command line (an OpenRouter provider through a local proxy, `harness/orproxy.py`), so nothing was
  written to `~/.codex`. Dan approved this raw call for the DeepSeek runs.
- **One tool, vision only.** The model's only tool is `./vm` (`harness/vm`): `screenshot` (a 1280 x 800 PNG
  that the model opens with Codex's image viewer), `click`, `drag`, `scroll`, `key`, `type`, `wait` and
  `done`, with a cap of 60 calls. Clicks and keys run as an AutoHotkey one-liner in the desktop session
  (`harness/vmfiles/act.ahk`). Chords go out with the same key timing as `test/picker-keys.ahk`. There is no
  window list and no rectangle readout.
- **The prompt** (`harness/prompt-base.md`) is the task, the tool reference and a one-page cheat sheet of
  ahk-gordon's keys, layouts and picker taken from the README. It is identical for both models.
- **Fresh desktop per run** (`harness/reset.sh`):
  1. close every test window (`test/apps.ahk close`) and any leftover dialog;
  2. check the display is 1280 x 800 at 100%;
  3. restart `main.ahk` (`test/vm.sh main`);
  4. open the task's windows (`apps.ahk open`) and set the start state (`vmfiles/setup.ahk`): overlapping
     floating windows, Notepad on a fresh empty tab, then maximized or minimized as the task needs;
  5. confirm the start state fails the judge.
- **The judge** (`vmfiles/judge.ahk`) reads each window's DWM frame (`FrameOf`, `test/lib/winprobe.ahk`)
  and requires `RectEq` against its cell. The cell comes from the independent formula of
  `test/snap-test.ahk` (`ExpectCell`), computed on the measured work area. The window must also be
  neither minimized nor maximized. Task 4 also requires that the dialog is gone and was not answered
  "Install now". The model's "done" message was never used.
- **Judge check before any model run:** the real hotkeys' result passed, a 6-pixel nudge failed, and the
  start states failed. Hand check after the runs: the final screenshots of 8 runs (both models, tasks 1, 3,
  4, 5) show each window exactly where the judge measured it. There were no failures to check.
- **Logged per run:**
  - steps, from the tool's `steps.jsonl`;
  - wall time;
  - tokens, from the Codex session file;
  - picker picks and layout keys, from `main.ahk`'s own logs (`SNAP_PICKER_LOG`, `SNAP_SPLIT_LOG`);
  - for DeepSeek, OpenRouter's generation record of every call (host, snapshot, cost).

  Two smoke runs (task 2, one per model) proved the harness and are not in the tables.

## Caveats

- **DeepSeek ran on Fireworks, not on DeepSeek's own servers.** Dan's OpenRouter privacy setting
  excludes DeepSeek's own endpoint (paid prompts may be used for training). Every one of the 236 calls was
  pinned to Fireworks with no fallback, and every one came back as Fireworks serving
  `deepseek-v4.1-flash-20261214`. Fireworks lists the weights at full precision and charges DeepSeek's own
  price ($0.15 in, $0.60 out per 1M tokens). The host matters for clicking: in the same image test,
  Fireworks, Together and DeepInfra gave the right coordinates. Baseten and Alibaba read the image but
  reported coordinates for a resized copy, which would make every click miss.
- **The two models don't get identical Codex tools.** Codex gives astra its script-style `exec` tool (which
  calls `view_image` inside it) and gives a custom provider plain function tools (`exec_command`,
  `view_image`). Codex decides this per model, not the harness. Both opened nearly every screenshot (one
  DeepSeek run opened 5 of 6).
- **Ceiling.** Both models passed everything, so these tasks only measure speed and consistency. Two
  things make them easier than real work: the cheat sheet names every key, and the desktop has 1 to 3
  windows.
- **Shared VM.** Another thread tested on the VM between runs, under the desktop lock, so never during a
  run. A browser window it left open was sometimes in the background of runs from both models. It did not
  change any result.
- **The other project's `note.txt` tab.** Notepad restores a tab with unsaved changes that some test left at
  `C:\Users\Public\note.txt` (fake account number and password). Setup showed a fresh empty tab on top
  instead, and the harness's empty tabs were closed afterwards. The file and that tab were left as found.
- **Astra's cost.** It is $0 extra per run on the ChatGPT seat, so cost per pass compares a seat against
  pay-per-use. No API list price for gpt-6-astra was used.

## Next

1. A harder second round before any routing proposal:
   - no cheat sheet (the model has to discover the picker);
   - 5 or 6 windows, with the target windows partly hidden;
   - one task spanning two apps (for example, copy a value from one window into another, then lay both out);
   - a display at 150%.
2. If deepseek-flash still passes, propose it as the computer-use fallback for when the Codex seat runs
   out: an OpenRouter route pinned to a host that passes the coordinate test.

## State left behind

The VM was brought down with `winvm down` at the end (`winvm status`: container absent). Before that:
- the test windows were closed;
- the harness folder `C:\ahk-gordon\eval` was deleted;
- `main.ahk` was stopped;
- Notepad was back to its one `note.txt` tab.

Nothing was changed in ahk-gordon's tests, the routing card or `routes.tsv`.
