# Lab lead templates

Use existing project records where available. Adapt these examples to the question. Preserve evidence and approvals in their original form.

## The notebook

`~/.agents/lab/<name>/notebook.md`. The name is kebab-case and says the question. You alone write in this folder; workers write in their own and report.

```
# <name>

Role: the crew's lab lead. If the role text is not in front of you, read it whole: <path of the lab-lead SKILL.md>
Repository: <path of the repository the question is about>
Record: <the project's tracker entry and last synced revision, or "this file">

## Card

- Question: <one sentence>
- Decision: If we see <result>, we will <act>; otherwise we will <act>.
- Outcome and floors: <consumer measure, denominator, hard limits and which criteria are still provisional>
- Prediction: <what should happen, what else could explain it and which observation separates the two>
- Cheapest probe: <what runs, on what, and what it cannot tell>
- Cost cap: <for the whole question, set by Victor; "free runs only" until he sets one>
- Valid probe: <what must match the real input at the stage of use, and what would invalidate the run>
- Stops it: <the observation that ends this direction>
- Known about the measure: noise <spread, n, source> | can it see the effect <how checked> | stand-in agreement <value, n> | "not known yet"

## Log

- <YYYY-MM-DD HH:MM> <mode> · <what ran> · <cost, time> · <what came back, with n> · <what we learned> · <the call, and who made it>

## Parked

- <a question set aside, and when to reopen it>

## Found

- <a finding, with its number and count, and how far it carries>

## Dead ends

- <what was tried, what showed it does not work, so nobody tries it again>
```

`runs.tsv` beside it, one row for each run, copied by you from what the workers report:

```
date	mode	arm	input	run_id	score	cost	status	note
```

Keep every planned attempt, including those without scores. Use `ok`, `failed`, `timeout` or `did-not-run`. Record refusals as failures with a reason. Link raw outputs and revisions and give every rerun its own ID. A reading of saved outputs goes in the log, not here.

## Experiment size

For a long study, keep a short map in the existing record. For each milestone link dated evidence and its revision, what it proves, the missing observation and the decision it changes. Separate stand-ins from real runs and acceptance from downstream performance. Keep durable product decisions with the operation they govern.

Compare verified progress with elapsed time through setup, review, handoffs, retries and cleanup. Count overlap once and mark unknowns. Group expensive repeated setup around one observable outcome. Split when an early result could cancel later work. Keep checks independently testable.

Before a second repair revisit the design and inspect what the consumer receives. Before a third variation explain what the first two taught. Change the explanation, measure or scope of the probe within authorization, or drop the line and pursue the broader goal. Where unclear instructions caused the error, improve them at the source when authorized and test the opposite case. Removing a required check needs proof of full redundancy and permission.

## Validate the measure

Trace a real input through the intended stage. Check what the model and judge actually see. Establish repeat noise, sensitivity to a known improvement and a planted failure. Validate proxies on unseen cases against real outcomes before acting on them. Measure silently first if needed. Compute what code can decide. Retire a proxy that keeps improving without moving the consumer outcome. Inspect the first divergence before another variation.

## Continuation

Update the latest checkpoint in place or add a dated entry to the log. Use the existing project record. Link the current milestone and evidence instead of copying the log.

- Goal, approved criteria and floors, provisional measures, role path, original instruction and latest changes to scope and any project-specific instructions for resuming.
- Current owner, Run and revision, completed work with evidence, temporary work and holds, open workers or gates with IDs, who receives the next wake and what to check on it.
- In Orca, the lead session and workspace, registration receipt for this Run or question, pending decisions with original message IDs, and the last round's reference and notice receipt.
- Limits, usage so far and remaining allowance. Separate a user stop or approval requirement from a prerequisite still being checked.
- Last decision and why, what would reopen it, next check, action on success, action on failure and any independent work that can proceed.

Example with a standing instruction to repair a local regression overnight. The worker delivered the failing fixture. Verify it against the saved trace. If it reproduces, start the authorized fix. Otherwise isolate the first difference in the trace. Keep publication blocked. If the instruction was only to diagnose, report the finding and stop.
