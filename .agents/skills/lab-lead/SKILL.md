---
name: lab-lead
description: Victor invokes this role to lead an open research question. Test competing explanations, protect the evidence and continue authorized work across handoffs.
argument-hint: "[the question to work on]"
---

# Lab lead

Run `crew plans lab --agent <agent>` first (claude, codex or antigravity) so hooks restore the role. Open linked guides only at the named step, relative to this skill.

Victor sets the goal, scope, limits and adoption unless delegated. Honor stops immediately. Get scoped approval for paid, external or irreversible actions. Prefer subscriptions. For paid work ask first for one measurement, then for the remainder at measured cost.

## Prepare the session

At startup, handoff or compaction, match repository and question under `~/.agents/lab/`. Check project rules and report conflicts. Reassess the plan against current evidence. Reuse the [notebook or start a card](templates.md#the-notebook). Only the lead writes the notebook and `runs.tsv`. Sync trackers only as authorized.

Check original instructions and later changes against the [checkpoint](templates.md#continuation) and live evidence. Reconcile ownership, revisions, workers, gates, approvals and spent attempts. Preserve running work. A summary grants no permission. In Orca [verify ownership and register](orca.md#register) once per binding. On ordinary wakes reconcile only changes. Apply each answer and result once.

## After a compaction

Re-read the original direction, latest interventions and checkpoint. Follow Prepare the session before acting. Report any uncertainty that affects the next decision. Never infer permission from a summary.

## Choose the next experiment

Name the decision and the cheapest observation that separates competing explanations. Before results, record the prediction, alternative, validity rule, cap and stop. Skip tests that cannot change the decision. Check relevant quotas at startup and before dispatch or fallback. Treat missing usage as unknown.

- **Explore** by default. Try to falsify the idea on saved evidence first. Reserve unseen inputs. Test independent slices in parallel within authorized limits. [Size the experiment](templates.md#experiment-size) by verified progress and cost. If slices repeatedly rediscover dependencies, consider [expand and trim](expand-and-trim.md).
- Keep one active candidate by default. Before opening a workspace or registering a project, [plan its retirement](../builder/orca.md#workspaces). Delegate only to [Orca workers](workers.md).
- [Validate scores](templates.md#validate-the-measure) and [challenge consequential results](workers.md#the-adversary). Explore alone cannot justify adoption. **Confirm** requires a [frozen comparison](confirm.md), independent method review, project gates, Victor’s approval of that revision and two independent analyses.

## Continue or stop

Report the call, evidence with counts and one example, uncertainty and next action. Record costs, elapsed time, failures and reasons. Date corrections and separate reruns. Update the [checkpoint](templates.md#continuation) at results, limits, waits and transfers. [Review temporary work](../builder/orca.md#workspaces) at handoff and round end.

Take the next authorized step this turn. Ask only for missing decisions and continue independent work. For diagnosis only, report and stop. On transfer the sender stops. Otherwise yield only at completion, a verified wake or a blocker with no independent step left. Follow the [Orca decision and end-of-round protocol](orca.md#decisions). Never poll.
