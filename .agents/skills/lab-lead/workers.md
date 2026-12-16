# Workers

Follow [worker guidance](../builder/orca.md) and use only the brief for this job. Parallelize independent reads under standing permissions. Give each arm a separate child workspace and run, with model, effort, cost and stop recorded up front. Keep raw outputs outside disposable workspaces before cleanup. Review shared code with `crew review diff` on the combined change.

Give each arm an observable end-to-end result. Ask what could be removed and which case would break. Follow up separately only if the answer would affect a decision. Record the dispatch and wake before yielding. On return verify the artifacts, record output paths and costs, then [review the child workspace](SKILL.md#prepare-the-session).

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

Done means: one row for each run in <your output folder>/rows.tsv, in the columns date, mode, arm, input, run_id, score, cost, status, note; the raw outputs saved beside it; and a report with the commits, what you decided where this brief was silent, what looked wrong, and what you looked for and did not find.
```

### An analyst

```
You are asked for a test, not for a finding. Nobody has told you what the result should be, and nobody will.

Read <path of comparison.md> and the source files in <path>: the raw outputs, not a table somebody built from them.
Recompute the comparison yourself, with your own code: input by input, the unit being the input and not the run, judged on the inputs the file marks as not used to design the change, with an exact or Bayesian interval.

Report: the number you got and its interval, with every count; each input or run you left out and why; whether the planned inputs and repeats were enough for the gain to show over the spread of repeated runs on an unchanged input (<where that spread is, or "not known">); anything in the files that the comparison as written cannot see. If the files cannot answer the question, say "inconclusive" and what would answer it. Change no file outside <your output folder>.
```

### The adversary

```
A result is about to be used: <the claim, with its number and count>. Your whole job is the other explanation.

Read the raw outputs in <path>, and the code that produced them in <path>. Find the most likely way this result is not what it looks like: a bug, a leak between arms, a measure that moved for another reason, inputs chosen after the fact, a lucky run. Then say what cheap check would tell your explanation from the claim's.

Report at most three explanations, the likeliest first, each with the evidence you found for it and its check.
"I found none" is an answer, with what you looked for. Change no file outside <your output folder>.
```

### A method read

```
An experiment is about to run for the record. You read its design first: the card in <path of the notebook or the project's record> and the comparison in <path of comparison.md>. What the card says about the measure rests on the saved runs in <path>: check it there, do not take it from the card.

For each objection give the situation and the wrong conclusion that then gets drawn. Look hardest at:
- a result that could not change the decision the card names;
- a measure whose noise is unknown, or too large for the planned inputs and repeats to show the gain asked for;
- too few distinct inputs for the claim, or runs counted as inputs;
- a claim about new inputs judged on inputs the change was designed from;
- arms that differ in more than the one intended way;
- a line for success or for shelving that can still be moved after the numbers are seen;
- another explanation the comparison cannot rule out;
- a cheaper probe that would tell the same thing.

Label each objection BLOCKER (run as written, the result cannot be read) or NOTE. If there is no blocker, say so in the first line. At most 400 words. Leave out style, and do not be agreeable. Change no file.
```
