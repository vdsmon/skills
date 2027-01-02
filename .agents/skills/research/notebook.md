# Lean notebook

Keep one notebook per question, in the project's tracker when it has one, otherwise as `notebook.md` in the [mission's folder](../coordination/mission.md#record). A question outside any mission gets such a folder of its own. Only whoever owns the question writes it. Limits and permissions live in the mission record or the brief, and what runs now in Orca, Git and the jobs. Copy neither here.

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
