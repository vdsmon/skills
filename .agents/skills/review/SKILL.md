---
name: review
description: Gets an independent read from a model family that wrote none of the work, and weighs the findings. Use before a change to logic, scripts or hooks lands, for a plan before it is built, for a premortem of a premise or surprising result, for a grilling's record or a blind read of a comparison, or when Victor asks for an independent or second-model review. Not for reviewing someone else's pull request.
---

# Independent review

A review needs no role and no mission.

## Ask for a read

Run `"<skill-base-dir>/scripts/review.sh" <kind> ...` from your Orca workspace, where `<skill-base-dir>` is the folder of this file:

| Kind | Arguments | For |
|---|---|---|
| `plan` | `<plan.md>` | A plan before anyone builds it |
| `diff` | `<plan-or-purpose-file> <repo> <base> <head>` | The combined committed change |
| `premortem` | `--wrote <family> <framing-file>` | A premise, direction or surprising result, from its primary artifacts |
| `grilling` | `<plan.md>` | The record of a [grilling](../grilling/SKILL.md) |
| `method`, `analysis` | `--wrote <family> <comparison.md> <evidence-file>` | A blind read of a [decisive comparison](../research/confirm.md), before and after its run |

Check [usage and workspace](../coordination/orca.md#dispatch) first. The command prints the review's folder, by default in `reviews/` beside the first file. Record it and end the turn. When Orca wakes you, run `review.sh collect <folder>` and read the saved answer and any reminder. By then the copy of the code is gone: `revs.txt` in the folder names the commit.

- **Exit 5:** wait for the next wake, also after a fenced quota fallback.
- **Exit 3:** no eligible family remains. Hold what depends on the read and go on with the rest.
- **A refusal at the read limit:** follow the [stop rule](#weigh-the-findings).
- **Any other error:** inspect the receipt and dispatch before retrying.

To read a plan or diff again, keep the same output directory. The command matches answered plans by principle and diffs by commits. It gives the next reader the last answer and, when separable, the edits since then.

A review belongs to the harness session that started it, which `collect` recognizes without a flag. A successor after a handoff, or a fork that carries the work on, takes it over by adding `--from self`, the address where Orca wakes it. The review changes hands once such a command starts another reader. A shell that names no session has to pass `--from` every time, also to start.

## Who may read

Only a family that shaped none of the work, whatever the quota. The command excludes the plan holder or the families in the diff's commit trailers. Add `--wrote <family>` for every other contributor, including previous holders. Premortem, method and analysis reads need every writer named. Use `--exclude` for a family that is unavailable or ineligible. Both take a model family (`claude`, `gpt`, `gemini`) or an agent ID (`claude`, `codex`, `antigravity`).

`REVIEW_MODEL` sets the model Codex reads with, `REVIEW_CLAUDE_MODEL` and `REVIEW_ANTIGRAVITY_MODEL` do the same for theirs, and `REVIEW_<AGENT>_EFFORT` sets the effort. None of them picks the family. Repeat the same overrides on `collect`, which may start a fallback.

When Victor names the reader's model, set that agent's variable and exclude both other families, so nothing else reads in its place: `REVIEW_MODEL=<gpt model id>` with `--exclude claude --exclude gemini`. A named model never becomes independent of its own family's work. Exit 3 then means the named model cannot give this read. Pass on the reason it printed, so that Victor can choose another, through your caller if you have one.

## Before a change lands

- **The reader looks for defects** in the combined committed diff, once per change.
- **You judge what it cannot:** coherence, interfaces, growth and fit with the purpose. Start from `git diff --stat <base> <head>`. For whatever grew most, cut it or know why it is worth keeping. Read what is decisive, such as a shared contract, a risky path or whatever a report calls surprising, and leave the rest to the reader.

## Weigh the findings

For a plan or a diff, weigh each blocker before fixing anything. Write one line on whether the failure was seen or derived, where else the mechanism lives and whether a fresh design would keep the fix. Fix real defects. Record each decline and its reason under `Accepted trade-offs` in the plan or purpose file. A finding that would change the objective, criteria or limits is not yours to settle: take it to whoever set them, in the reader's own words.

**Normally one or two reads, at most three per plan or diff.** Stop when there is nothing to fix. Check fixes yourself. Get another read only if a fix changes the design or you cannot prove it with your own check. That read covers only whether the fixes worked and what they broke. If the same spot needs another repair, redesign or cut it.

After the third read, verify the last fixes yourself and proceed with declines on record. Cut or redesign any part that still fails or that you cannot verify.
