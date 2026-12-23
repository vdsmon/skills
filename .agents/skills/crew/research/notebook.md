# Lean notebook

Keep one notebook per question in `~/.agents/lab/<name>/notebook.md`, or in the project's tracker when it has one. Only the Architect writes it. It has two parts.

## Living state

About 15 lines at the top, updated in place. A fresh Architect should be able to continue from these alone.

```
# <question as a kebab-case name>

- Question: <one sentence>, and the decision it changes: <which>
- Criteria and floors: <consumer measure, denominator, floors; mark each provisional one>
- Limits: <budget, spent so far, what still needs Victor's approval>
- Proven: <fact, count, link to raw evidence>
- Open now: <the one decision being worked on>
- Next check: <what runs, what each result leads to, open workers and their wake>
```

## Decision log

Append only. Add an entry when something changed a decision, and leave routine progress out.

```
- <YYYY-MM-DD>: <what changed the decision>. Evidence: <link>. Call: <what was decided, by whom>.
```

Correct an old entry with a new dated one.

## Runs

Keep `runs.tsv` beside the notebook only when comparing several planned attempts. Give every planned attempt a row and every rerun its own `run_id`. Status is `ok`, `failed`, `timeout`, `refused` or `did-not-run`.

```
date	mode	arm	input	run_id	score	cost	status	note
```
