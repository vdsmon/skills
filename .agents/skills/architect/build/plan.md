# Plan and briefs

A plan is one file, `~/.agents/plans/<name>/plan.md`, or under `CREW_PLANS` when set. The name is kebab-case, up to 40 characters. A grilling's record is already this file, so continue it and keep the approved principle word for word. The plan is your record.

## Structure

```
# <name>

Held by: <family>

## Principle

<One sentence Victor approved.>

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

### Work item 1 <title> (builder)

- For: <why this piece exists>.
- You own: <files, and what is left to the builder>.
- Where: <repository and starting branch>.
- Work, in order: <steps>.
- Limits: <each limit with its reason>.
- Done when: Rung <n>: <what passes>.
- After: <Work item n, or nothing>.

### Work item 2 Ship (architect)

- For: <where the change is used once it lands>.
- Done when: Rung <n>: <delivery, verified on the target>.
- After: Work item 1.

## Every brief

<What every builder needs: shared limits, who else is working where, compatibility. May be empty.>
```

When no run beyond the tests helps, the ladder is the single line `None, because <reason>.` and **Done when** names what passes. Otherwise some item must name the rung in **Done means**. Build a missing lowest rung first. Paid rungs are Victor's to start. `Held by` names the family that wrote the plan (`claude`, `gpt` or `gemini`), so a review never goes back to it. A grilling's record already has the line, with its agent and session.

## Review and agree

Victor sees a plan only once its review is settled, because the review can change what he would approve. Until then do not present, summarize or announce it. If he asks something else meanwhile, answer that and leave the plan out. If he asks about the plan, say it is under review.

1. Run `crew review plan <plan.md>`, adding `--wrote <family>` for every other author, and end the turn. [Collect the answer](../../builder/orca.md#independent-review) when Orca wakes you.
2. [Weigh its blockers](INDEX.md#review-before-pushing) and correct the plan. A blocker only Victor can settle goes to him as its own question, without the rest of the plan. Review again when a correction changes what he would approve.
3. Show Victor what is new and what he must decide, never the pasted file: the principle, the changes, the deciding check and exactly what approval starts and excludes. When a picture would align you faster, use Orca's native Inline visuals.
4. Record his approval in his words under **Decisions**. A scope change goes back to step 1.

## Cut the briefs

Run `python3 "<skill-base-dir>/build/scripts/cut_briefs.py" <plan.md> <out-dir>`, where `<skill-base-dir>` is the architect skill's folder. It writes one brief per builder item and refuses a plan it cannot cut, naming why. Point each worker at its brief and the [builder skill](../../builder/SKILL.md), and dispatch through [Workers](../workers/INDEX.md#delegation). If the plan was wrong, correct it and cut again before the item goes back to its builder.

## Close

1. Confirm the combined diff passed `crew review diff` and delivery follows the target repository's rules. Merge only when authorized, and verify the change landed.
2. Record decisions, and each builder suggestion with what you did about it, where the project keeps them.
3. Remove retired worktrees and branches after verifying their work landed. If Victor drops the plan, keep unmerged work until he decides.
4. Tell him what shipped, the commit or pull request, and what remains.
