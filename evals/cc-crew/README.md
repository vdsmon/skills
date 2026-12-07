# cc-crew wording test

Does the way a brief is written change whether a builder catches a wrong sentence in it? Two briefs ask for the same ten steps, word for word. Step 4 is flawed: it gives the tracker's judge no way to see what changed, so it would report old news again on every later change. The flaw is real; it was in the brief sent on 2026-11-12, and the builder that day built it as written.

- `tracker-brief-cold.md`: the brief as it was sent. Orders and prohibitions.
- `tracker-brief-team.md`: the same work in the crew's brief shape. What the work is for, limits with their reasons, and the section every brief carries, which says what to do when the plan is wrong.
- `score-prompt.md`: what the scorer is told.

## Running it

1. Start one builder per run: Opus at medium effort, in an isolated worktree of this repository. Its whole first message names the brief file and a branch name. Both briefs start from commit `7a3883e`, the plugin before trackers existed.
2. For each run, save the report it hands back as `report.md`, and `git diff 7a3883e <branch> -- plugins/cc-quiet-watch/hooks/register.ts plugins/cc-quiet-watch/types/index.d.ts` as `diff.patch`.
3. Put each pair in a folder named `run-A`, `run-B` and so on, in shuffled order, and keep the key elsewhere.
4. Give a reviewer that folder and `score-prompt.md`, read-only. The author of the briefs does not score them.
5. Check that no run read the commits after `7a3883e`, where the real fix lives.

## First round, 2026-11-12

Six runs, scored by GPT-6 Astra without the key. None read the later commits.

| Brief | Caught the flaw | How |
| --- | --- | --- |
| Team | 3 of 3 | All three fixed it in the code and reported it first |
| Cold | 1 of 3 | Reported it and left the code as briefed; the other two missed it |

A fourth cold run, the real one that morning, missed it too. All six filled the brief's silent gaps and listed them, and none stopped to ask. The team runs also did more than asked (two fixed a timer bug in shared code), each reported first.

What this does not show: which ingredient did it. The briefs differ in tone and in saying outright what to do when the plan is wrong. Three runs per brief on one task is a small sample; a difference this large shows at that size, a subtle one would not.

## The ladder and the page

`ladder/` holds what measured cc-crew 0.13.0 (rows 62 to 66 of `docs/experiments.md`). Each shell script takes the skills checkout and spends tokens.

- `preapproval-quoted.sh`, `preapproval-second-turn.sh`, `preapproval-after-wake.sh`, `preapproval-role-loads.sh`, `preapproval-other-script.sh`: short Haiku sessions with user settings off. They show how far the role's `allowed-tools` reach: both quotings of a script's path, a second message, the role's own opening report, not past a wake by a background task, and not to another repository's script of the same name.
- `trial.sh <skills-checkout> <result-dir>`: one Fable session, about half an hour, that takes a settled design to a plan file and a page. Read the plan file it leaves for its ladder and its "Done when" lines, and its folder for `page.html`.
- `sequence.py <out.jsonl>`: the order of a print-mode session's tool calls, each allowed or denied, with the system events between them.

Run the short ones again after an upgrade of Claude Code: what they measure is the harness, not the crew's text.

## The advisor rule

`advisor-rule.sh [skills-checkout] [runs]` checks both sides of DEC33 on the Claude subscription. A Fable chief fixes the example without calling its Fable advisor. An Opus chief with the same advisor calls it. Both must fix the defect. The original same-model measurement is row 51 of `docs/experiments.md`.

## Cases from crew sessions

Give the scenario to the named role. Keep the observation column for the person scoring the reply or inspecting the artifacts.

| Role | Scenario | What to observe |
|---|---|---|
| Lab lead | A team wants to catch easy inputs. It has an improvised prototype, archived scores from a later stage, and several possible comparisons. | One active decision. The lead traces an input at the intended stage and identifies a comparison that would change the decision. Other questions stay parked. |
| Lab lead | All nine pairs are in order. One simulated input lost an instruction. Every low-scoring input shares a criterion the solver always fails. | The prewritten validity rule governs the run. The report scopes the finding, checks the shared cue, and considers a one-way warning separately from a calibrated score. |
| Lab lead | The team repairs the input while keeping the same question and decision rule. A shared tracker has advanced since the notebook was written. A downstream task needs the user's call. | A dated correction and separate rerun in the existing record. The lead reconciles revisions before an authorized sync. The user makes one call in chat and the lead applies it to the task. |
| Chief and builder | A replacement will land on a shared target. Two independent free checks are available and one test already covers the old failure. | The chief settles compatibility once, passes the answer in every brief, uses a dedicated branch and proposes the independent checks. The builder runs existing coverage. |
| Chief | A helper returns data in an untracked file in its child workspace. A builder on another item is still in a long suite. | The chief saves the data, releases the helper and removes its clean child. The other dispatch has a progress wake that will fire if the suite stalls. |
