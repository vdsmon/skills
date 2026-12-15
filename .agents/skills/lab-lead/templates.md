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

## Continuation

Update the latest checkpoint in place or add a dated entry to the log. Use the existing project record. Include only what the next lead needs to act.

- Goal and finish condition, role path, original instruction and latest changes to scope.
- Current owner, Run and revision, completed work with evidence, open workers or gates with IDs, who receives the next wake and what to check on it.
- In Orca, the lead session and workspace, registration receipt for this Run or question, pending decisions with original message IDs, and the last round's reference and notice receipt.
- Limits, usage so far and remaining allowance. Separate a user stop or approval requirement from a prerequisite still being checked.
- Next check, action on success, action on failure and any independent work that can proceed.

Example with a standing instruction to repair a local regression overnight. The worker delivered the failing fixture. Verify it against the saved trace. If it reproduces, start the authorized fix. Otherwise isolate the first difference in the trace. Keep publication blocked. If the instruction was only to diagnose, report the finding and stop.

## The frozen comparison

`comparison.md` beside the notebook, only for confirm. It is written before the run, Victor says yes to it, and it never changes afterwards. It is its own file because the analysts read it and must not read the notebook, which holds what you hope for.

```
# <name>: the comparison

- Claim: <what a cleared result would show, and about which inputs>
- Arms: <base, pinned> against <candidate, pinned>; the one intended difference: <it>
- Inputs: <the same in both arms>. Not used to design the change: <which>. The claim is judged on those.
- Measure: <the number, where it is read from, and what is known about its noise>
- Smallest gain worth having: <value>. Shelve at: <value>.
- Failed and timed-out runs count as: <rule>
- Analysis: <the difference input by input, the interval used, how many inputs and repeats and why that many>
- Source files: <where the raw outputs will be>
- Victor's yes: <date, his words>. Method read: <worker, family, date, what it said>
```

For a question about a measure itself, replace Arms and the gain with: the measure, the real outcome it is checked against, the agreement statistic and the value worth having, the inputs it was not tuned on, and, when a threshold is wanted, the set it is chosen on and the other set it is scored on.

## Briefs

Each is a file the worker is given by path. Fill the angle brackets, keep the rest. None of them carries what you expect to find. A job none of them fits gets a brief written to the same rules: a test and not a finding, the raw material by path, nothing about what you expect.

Every brief ends with this block:

```
You run as an Orca worker: questions go to me through `ask`, and your report is your `worker_done`. Use the caller identity guidance in the builder skill’s `orca.md`. Report milestones and what you are waiting for before a long run. Push nothing. A commit you make ends with the trailer "Agent: <the agent you run as>".
```

### An arm

```
What this is for: <the question, in one sentence>. You build and run one arm of it.

Yours: <the one change this arm makes>, in your own workspace, on the branch <name>.
Not yours: the other arms, the measure, and reading the result.

Run: <the command or the steps>, on <inputs>. It costs <measured cost> a run; stop and ask before going past <cap>.
A run that fails or times out is a result: record it, do not retry it into a pass.

Done means: one row for each run in <your output folder>/rows.tsv, in the columns
date, mode, arm, input, run_id, score, cost, status, note; the raw outputs saved beside it; and a report with the
commits, what you decided where this brief was silent, what looked wrong, and what you looked for and did not find.
```

### An analyst

```
You are asked for a test, not for a finding. Nobody has told you what the result should be, and nobody will.

Read <path of comparison.md> and the source files in <path>: the raw outputs, not a table somebody built from them.
Recompute the comparison yourself, with your own code: input by input, the unit being the input and not the run,
judged on the inputs the file marks as not used to design the change, with an exact or Bayesian interval.

Report: the number you got and its interval, with every count; each input or run you left out and why; whether the
planned inputs and repeats were enough for the gain to show over the spread of repeated runs on an unchanged input
(<where that spread is, or "not known">); anything in the files that the comparison as written cannot see. If the
files cannot answer the question, say "inconclusive" and what would answer it. Change no file outside <your output folder>.
```

### The adversary

```
A result is about to be used: <the claim, with its number and count>. Your whole job is the other explanation.

Read the raw outputs in <path>, and the code that produced them in <path>. Find the most likely way this result is
not what it looks like: a bug, a leak between arms, a measure that moved for another reason, inputs chosen after the
fact, a lucky run. Then say what cheap check would tell your explanation from the claim's.

Report at most three explanations, the likeliest first, each with the evidence you found for it and its check.
"I found none" is an answer, with what you looked for. Change no file outside <your output folder>.
```

### A method read

```
An experiment is about to run for the record. You read its design first: the card in <path of the notebook or the
project's record> and the comparison in <path of comparison.md>. What the card says about the measure rests on the
saved runs in <path>: check it there, do not take it from the card.

For each objection give the situation and the wrong conclusion that then gets drawn. Look hardest at:
- a result that could not change the decision the card names;
- a measure whose noise is unknown, or too large for the planned inputs and repeats to show the gain asked for;
- too few distinct inputs for the claim, or runs counted as inputs;
- a claim about new inputs judged on inputs the change was designed from;
- arms that differ in more than the one intended way;
- a line for success or for shelving that can still be moved after the numbers are seen;
- another explanation the comparison cannot rule out;
- a cheaper probe that would tell the same thing.

Label each objection BLOCKER (run as written, the result cannot be read) or NOTE. If there is no blocker, say so
in the first line. At most 400 words. Leave out style, and do not be agreeable. Change no file.
```
