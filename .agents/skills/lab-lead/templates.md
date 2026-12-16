# Lab lead templates

Where the project has its own card or tracker format, use that one and keep these for what it lacks.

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
- Mode: explore | confirm (the comparison is in comparison.md)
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

A run is one execution that gives a score. `status` is one of `ok`, `failed`, `timeout`, `did-not-run`, and a run that did not run stays in the table with its reason. A reading of saved outputs goes in the log, not here.

## Validate the measure

Trace a real input through the intended stage. Check what the model and judge actually see. Establish repeat noise, sensitivity to a known improvement and a planted failure. Validate proxies on unseen cases against real outcomes before acting on them. Measure silently first if needed. Compute what code can decide.

## Continuation

Update the latest checkpoint in place or add a dated entry to the log. Use the existing project record. Include only what the next lead needs to act.

- Goal and finish condition, role path, original instruction and latest changes to scope and any project-specific instructions for resuming.
- Current owner, Run and revision, completed work with evidence, open workers or gates with IDs, who receives the next wake and what to check on it.
- In Orca, the lead session and workspace, registration receipt for this Run or question, pending decisions with original message IDs, and the last round's reference and notice receipt.
- Limits, usage so far and remaining allowance. Separate a user stop or approval requirement from a prerequisite still being checked.
- Last decision and why, what would reopen it, next check, action on success, action on failure and any independent work that can proceed.

Example with a standing instruction to repair a local regression overnight. The worker delivered the failing fixture. Verify it against the saved trace. If it reproduces, start the authorized fix. Otherwise isolate the first difference in the trace. Keep publication blocked. If the instruction was only to diagnose, report the finding and stop.
