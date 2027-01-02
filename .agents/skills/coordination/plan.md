# Plan and briefs

Keep one `plan.md` in the [mission's folder](mission.md#record), for a delegated part beside its brief. Continue a grilling's record in place and keep the approved principle word for word.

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

1. Get a [`plan` review](../review/SKILL.md), naming every other author, and end the turn.
2. When Orca wakes you, collect it and [weigh the findings](../review/SKILL.md#weigh-the-findings) as you correct the plan.
3. The plan itself needs no approval. Apply [Decide](mission.md#decide) before building.

Resolve questions as they arise, but keep the plan out of the conversation until review settles. Then whoever talks with Victor shows him what is new and what follows from it, never the pasted file, with Orca's native Inline visuals when a picture aligns you faster.

## Cut the briefs

Run `python3 "<skill-base-dir>/scripts/cut_briefs.py" <plan.md>`. It writes one [brief](delegation.md#briefs) per `(worker)` item into `briefs/` beside the plan, or says why it cannot. The cutter omits `Decisions`. Put what matters in the item or `Every brief`. Point each Worker at its brief and this skill. A part that needs a plan of its own is not an item here: it goes to [another Coordinator](delegation.md#briefs). If the plan was wrong, correct it, keep the item numbers and cut again before the item goes back to its Worker.

## Close

1. Confirm the combined diff passed its review. [Land it](build.md#landing) by the target repository's rules, [merging only when authorized](mission.md#decide), and verify the change landed.
2. Record decisions, and each Worker's suggestion with what you did about it, where the project keeps them.
3. [Clean up the worktrees](orca.md#workspaces). Keep the unmerged work of a dropped plan and say where it is.
4. Tell Victor, or your caller, what shipped, the commit or pull request, what was decided without asking and what remains. Then [go on with the mission](mission.md#keep-going).
