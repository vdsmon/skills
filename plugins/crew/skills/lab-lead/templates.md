# Lab lead templates

Where the project has its own card or tracker format, use that one and keep these for what it lacks.

## The notebook

`~/.agents/lab/<name>/notebook.md`. The name is kebab-case and says the question.

```
# <name>

Role: the crew's lab lead. If the role text is not in front of you, read it whole: <path of the lab-lead SKILL.md>
Repository: <path of the repository the question is about>
Record: <the project's tracker entry, or "this file">

## Card

- Question: <one sentence>
- Decision: If we see <result>, we will <act>; otherwise we will <act>.
- Mode: explore | confirm
- Cheapest probe: <what runs, on what, and what it cannot tell>
- Cost cap: <for the whole question, set by Victor; "free runs only" until he sets one>
- Stops it: <the observation that ends this direction>
- Known about the measure: noise <spread, n, source> | can it see the effect <how checked> | stand-in agreement <value, n> | "not known yet"

## Frozen comparison

Only for confirm, written before the run and never changed after it.

- Arms: <base, pinned> against <candidate, pinned>; the one intended difference: <it>
- Inputs: <the same in both arms; which were not used to design the change>
- Measure: <the number, and where it is read from>
- Smallest gain worth having: <value>. Shelve at: <value>.
- Failed and timed-out runs count as: <rule>
- Analysis: <the comparison input by input, the interval used, who computes it>
- Method read: <worker, family, date, what it said>

## Log

- <YYYY-MM-DD HH:MM> <mode> · <what ran> · <cost, time> · <what came back, with n> · <what we learned> · <the call, and who made it>

## Found

- <a finding, with its number and count, and how far it carries>

## Dead ends

- <what was tried, what showed it does not work, so nobody tries it again>
```

`runs.tsv` beside it, one row for each run:

```
date	mode	arm	input	run_id	score	cost	status	note
```

A run is one execution that gives a score. `status` is one of `ok`, `failed`, `timeout`, `did-not-run`, and a run that did not run stays in the table with its reason. A reading of saved outputs goes in the log, not here.

## Briefs

Each is a file the worker is given by path. Fill the angle brackets, keep the rest. None of them carries what you expect to find. A job none of them fits gets a brief written to the same rules: a test and not a finding, the raw material by path, nothing about what you expect.

### An arm

```
What this is for: <the question, in one sentence>. You build and run one arm of it.

Yours: <the one change this arm makes>, in your own workspace, on the branch <name>.
Not yours: the other arms, the measure, and reading the result. Push nothing.

Run: <the command or the steps>, on <inputs>. It costs <measured cost> a run; stop and ask before going past <cap>.
A run that fails or times out is a result: record it, do not retry it into a pass.

Done means: one row for each run appended to <runs.tsv>, the raw outputs saved under <path>, and a report with
the commits, what you decided where this brief was silent, what looked wrong, and what you looked for and did not find.
```

### An analyst

```
You are asked for a test, not for a finding. Nobody has told you what the result should be, and nobody will.

Read <the card's frozen comparison> and the raw rows in <path>. Recompute the comparison yourself, from the rows,
with your own code: input by input, the unit being the input and not the run, with an exact or Bayesian interval.

Report: the number you got and its interval, with every count; each row you left out and why; whether the difference
is larger than the spread of repeated runs on an unchanged input (<where that spread is, or "not known">);
anything in the rows that the comparison as written cannot see. If the rows cannot answer the question, say
"inconclusive" and what would answer it. Change no file outside <your output folder>.
```

### The adversary

```
A result is about to be used: <the claim, with its number and count>. Your whole job is the other explanation.

Read the raw rows and outputs in <path>, and the code that produced them in <path>. Find the most likely way this
result is not what it looks like: a bug, a leak between arms, a measure that moved for another reason, inputs chosen
after the fact, a lucky run. Then say what cheap check would tell your explanation from the claim's.

Report at most three explanations, the likeliest first, each with the evidence you found for it and its check.
"I found none" is an answer, with what you looked for. Change no file outside <your output folder>.
```

### A method read

```
An experiment is about to spend money. You read its card before it runs: <path of the notebook>.

For each objection give the situation and the wrong conclusion that then gets drawn. Look hardest at:
- a result that could not change the decision the card names;
- a measure whose noise is unknown or larger than the gain the card asks for;
- too few distinct inputs for the claim, or runs counted as inputs;
- arms that differ in more than the one intended way;
- a line for success or for shelving that can still be moved after the numbers are seen;
- another explanation the comparison cannot rule out;
- a cheaper probe that would tell the same thing.

Label each objection BLOCKER (run as written, the result cannot be read) or NOTE. If there is no blocker, say so
in the first line. At most 400 words. Leave out style, and do not be agreeable. Change no file.
```
