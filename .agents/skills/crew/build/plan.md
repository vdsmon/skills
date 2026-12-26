# Plan and briefs

A plan is one file, `~/.agents/plans/<name>/plan.md`, or under `CREW_PLANS` when set. A Driver's sits beside its brief. The name is kebab-case, up to 40 characters. A grilling's record is already this file, so continue it and keep the approved principle word for word.

## Structure

```
# <name>

Held by: <family>

## Principle

<One sentence: the one Victor approved in a grilling, or the part of the confirmed objective this plan serves.>

## What this is for

<What exists today and what this plan makes true.>

## Decisions

- **<Title.>** <What was decided, by whom>. Why: <reason>.

## Accepted trade-offs

- <A review finding you declined>. Why: <reason>.

## The ladder

- Rung 1 <name>: <the cheapest useful run, what it skips and what it cannot tell>
- Rung 2 <name>: <a run closer to the consumer, with its measured cost or "not measured yet">

Done means: Rung <n>.

## Work

### Work item 1 <title> (worker)

- For: <why this piece exists>.
- You own: <files, and what is left to the Worker>.
- Where: <repository and starting branch>.
- Work, in order: <steps>.
- Limits: <each limit with its reason>.
- Done when: Rung <n>: <what passes>.
- After: <Work item n, or nothing>.

### Work item 2 Ship (holder)

- For: <where the change is used once it lands>.
- Done when: Rung <n>: <delivery, verified on the target>.
- After: Work item 1.

## Every brief

<What every Worker needs: shared limits, who else is working where, compatibility. May be empty.>
```

When no run beyond the tests helps, the ladder is the single line `None, because <reason>.` and **Done when** names what passes. Otherwise some item must name the rung in **Done means**. Build a missing lowest rung first. A paid rung runs only inside spending Victor has authorized. `Held by` names the family that wrote the plan (`claude`, `gpt` or `gemini`), so a review never goes back to it. A grilling's record already has the line.

## Review, then build

1. Run `crew review plan <plan.md>`, adding `--wrote <family>` for every other author, and end the turn. [Collect the answer](../review.md) when Orca wakes you.
2. [Weigh its blockers](INDEX.md#review-before-pushing) and correct the plan. Review again when a correction changes the design.
3. Build. The plan needs no approval. Only a change to the objective or the criteria [goes up](INDEX.md#review-before-pushing), as a question about that change alone.

Keep a plan out of the conversation until its review settles, because the review can change it. Then an Architect shows Victor what is new and what follows from it, never the pasted file, with Orca's native Inline visuals when a picture aligns you faster.

## Cut the briefs

Run `python3 "<skill-base-dir>/build/scripts/cut_briefs.py" <plan.md> <out-dir>`, where `<skill-base-dir>` is the crew skill's folder. It writes one brief per `(worker)` item, or says why it cannot. Point each Worker at its brief and [its guide](../worker.md). A front that needs a plan of its own is not an item here: it goes to [a Driver](../delegation.md#briefs). If the plan was wrong, correct it, keep the item numbers and cut again before the item goes back to its Worker.

## Close

1. Confirm the combined diff passed its review. Landing is the Architect's, unless a Driver's brief gives it to the Driver. Deliver by the target repository's rules, [merging only when authorized](../mission.md#decide), and verify the change landed.
2. Record decisions, and each Worker's suggestion with what you did about it, where the project keeps them.
3. [Clean up the worktrees](../orca.md#workspaces). Keep the unmerged work of a dropped plan and say where it is.
4. An Architect tells Victor what shipped, the commit or pull request, and what remains. Then [go on with the mission](../mission.md#keep-going).
