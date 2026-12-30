# Lean notebook

Keep one notebook per question at `lab/<name>/notebook.md` under Crew home (nonempty `CREW_HOME` or `~/.crew`), beside a Driver's brief, or in the project's tracker when it has one. Only the Architect or Driver who owns the question writes it. Limits and permissions live in the [mission record](../mission.md#record) or the Driver's brief, and what runs now in Orca, Git and the jobs. Copy neither here.

## Living state

About 10 lines at the top, updated in place. A successor should understand the question from these alone.

```
# <question as a kebab-case name>

- Question: <one sentence>, and the decision it changes: <which>
- Measure: <consumer measure, denominator, floors; mark each provisional one>
- Proven: <fact, count, link to raw evidence>
- Open now: <the one decision being worked on>
- Next check: <what it tests, and what each result leads to>
```

## Decision log

Append only. Add an entry when something changed a decision, and leave routine progress out.

```
- <YYYY-MM-DD>: <what changed the decision>. Evidence: <link>. Call: <what was decided, by whom>.
```

## Runs

Keep `runs.tsv` beside the notebook only when comparing several planned attempts. Give every planned attempt a row and every rerun its own `run_id`. Status is `ok`, `failed`, `timeout`, `refused` or `did-not-run`.

```
date	mode	arm	input	run_id	score	cost	status	note
```
