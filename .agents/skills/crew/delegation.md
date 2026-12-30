# Delegation

Hand over an outcome and the reason for it, and leave the how to whoever takes it. Before the first dispatch, read the [shared Orca rules](orca.md).

## Whom to open

- **Driver**, only from the Architect. A front that needs its own investigation, plan or group of Workers, also when nobody knows yet how to split it. An audit with dozens of readers is one front: the Driver reads their reports and you read one.
- **Worker.** One bounded result whose brief you could write now, a build or an open question.
- **[Helper](orca.md#operational-helpers).** One command or wait.
- **[Independent reader](review.md).** `crew review plan|diff|grilling|method|analysis` for the work itself. `crew review premortem` to attack a premise, a surprising result or an open strategic question from primary artifacts, before a big cycle or an answer builds on it.

## Models and effort

`crew model [family] [alias]` resolves current model IDs and efforts. Aliases are `claude` opus, fable, sonnet, haiku; `gpt` astra, sol, terra, luna; `gemini` neon, carbon, helium, hydrogen. A model Victor names wins.

- **A front, heavy implementation, a deep refactor.** `claude opus`, or `gpt astra` for a well-bounded slice.
- **Bulk checks and quick probes.** `claude haiku`, `gpt luna` or `gemini hydrogen`.
- **Effort.** `low` or `medium` for waits, mechanical changes and routine checks, `high` for scoped production code and focused audits, `xhigh` or `max` for a front, critical architecture and ambiguous investigations.

## Briefs

Write the brief to a file and send its path. Include relevant project priorities and policy exceptions from your own brief or the [project](project.md#lookup). Link sources the agent can read. On a change, update affected briefs (including their source plans), then notify active owners down the chain. Recheck pending decisions before acting.

Orca's preamble forbids whatever the task does not allow, and ends a task that is only waiting for a review. So say what the agent may open and wait for, as the templates do. Name child worktrees after the front or slice, never after a role.

For a Driver, give the outcome and not your split. Put the file in a folder of its own, where the Driver keeps its plan or notebook too. Keep the file under 5,500 characters, so that a compaction brings it back whole. A later change goes [into the file first](driver.md#your-brief-governs).

```
You are the Driver of <front> on Victor's crew. Open the crew skill and take the role.
Outcome: <what must be true at the end, and how we will know>.
Mission: <its objective and what this front changes in it, or that the front exists only under Full Send>.
Known: <evidence, what is ruled out, paths>.
Project: <priorities and exceptions>.
Limits: <scope, spending, what to leave alone>.
Permissions: <normal usage, or Full Send on <subscription> until <date, time, zone>>.
You may open Workers and Helpers. Keep waiting for them, for your reviews and for your jobs. Report once, to me, when the front is validated or has to end.
```

For a Worker:

```
You are a Worker on Victor's crew. <Build or find out> <one observable outcome>, because <what it is for>.
Project: <priorities and exceptions>.
Inputs: <paths, revision>. Write only in <scope>. You may open Helpers.
Limits: <cap, what to leave alone>. Push nothing.
Done when <check passes, or the question is answered with evidence>.
Raw outputs and failed runs go in <folder>.
```
