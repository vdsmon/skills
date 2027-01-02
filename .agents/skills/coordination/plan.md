# Plan and briefs

Keep one `<name>/plan.md` under `CREW_PLANS` or, by default, under `plans/` in Crew home (`CREW_HOME` or `~/.crew`). Empty overrides count as unset. A Driver's plan sits beside its brief. Use kebab-case, up to 40 characters. Continue a grilling's record in place and keep the approved principle word for word.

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
- You own: <files, open choices and relevant project priorities and policy exceptions>.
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

<Shared priorities, policy exceptions, limits, parallel work and compatibility. May be empty.>
```

When no run beyond the tests helps, the ladder is the single line `None, because <reason>.` and **Done when** names what passes. Otherwise some item must name the rung in **Done means**. Build a missing lowest rung first. A paid rung runs only inside spending Victor has authorized. `Held by` names the family that wrote the plan (`claude`, `gpt` or `gemini`), so a review never goes back to it. A grilling's record already has the line.

## Review, then build

1. Run `crew review plan <plan.md>`, adding `--wrote <family>` for every other author, and end the turn. [Collect the answer](../review.md) when Orca wakes you.
2. [Weigh the findings and apply the stop rule](INDEX.md#review-before-pushing) as you correct the plan.
3. The plan itself needs no approval. Apply [Decide](../mission.md#decide) before building.

Resolve questions as they arise, but keep the plan out of the conversation until review settles. Then the Architect shows Victor what is new and what follows from it, never the pasted file, with Orca's native Inline visuals when a picture aligns you faster.

## Cut the briefs

Run `python3 "<skill-base-dir>/build/scripts/cut_briefs.py" <plan.md> <out-dir>`, where `<skill-base-dir>` is the crew skill's folder. It writes one [brief](../delegation.md#briefs) per `(worker)` item, or says why it cannot. The cutter omits `Decisions`. Put what matters in the item or `Every brief`. Point each Worker at its brief and [its guide](../worker.md). A front that needs a plan of its own is not an item here: it goes to [a Driver](../delegation.md#briefs). If the plan was wrong, correct it, keep the item numbers and cut again before the item goes back to its Worker.

## Close

1. Confirm the combined diff passed its review. Landing is the Architect's, unless a Driver's brief gives it to the Driver. Deliver by the target repository's rules, [merging only when authorized](../mission.md#decide), and verify the change landed.
2. Record decisions, and each Worker's suggestion with what you did about it, where the project keeps them.
3. [Clean up the worktrees](../orca.md#workspaces). Keep the unmerged work of a dropped plan and say where it is.
4. An Architect tells Victor what shipped, the commit or pull request, what the crew decided and what remains. Then [go on with the mission](../mission.md#keep-going).
