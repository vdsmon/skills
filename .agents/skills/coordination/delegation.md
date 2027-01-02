# Delegation

Hand over an outcome and the reason for it, and leave the how to whoever takes it. Before the first dispatch, read the [shared Orca rules](orca.md).

## Whom to open

- **Another Coordinator**, only from the one who talks with Victor. A part that needs its own investigation, plan or group of Workers, also when nobody knows yet how to split it. An audit with dozens of readers is one part: its Coordinator reads their reports and you read one.
- **Worker.** One bounded result whose brief you could write now, a build or an open question.
- **[Helper](worker.md#helpers).** One command or wait.
- **[Independent reader](../review/SKILL.md).** A plan, a diff or a decisive comparison, and a premise, surprising result or open strategic question before a big cycle or an answer builds on it.

## Models and effort

`"<skill-base-dir>/scripts/model.py" [family] [alias]` resolves current model IDs and efforts. Aliases are `claude` opus, fable, sonnet, haiku; `gpt` astra, sol, terra, luna; `gemini` neon, carbon, helium, hydrogen. A model Victor names wins.

- **A part of its own, heavy implementation, a deep refactor.** `claude opus`, or `gpt astra` for a well-bounded slice.
- **Bulk checks and quick probes.** `claude haiku`, `gpt luna` or `gemini hydrogen`.
- **Effort.** `low` or `medium` for waits, mechanical changes and routine checks, `high` for scoped production code and focused audits, `xhigh` or `max` for a part of its own, critical architecture and ambiguous investigations.

## Briefs

Write the brief to a file and send its path. Copy in the project priorities and policy exceptions that bear on it, from your own brief or the [project note](../onboarding/SKILL.md#project-note), because the other agent has no access to Victor's notes. Link sources it can read. On a change, update affected briefs (including their source plans), then notify active owners down the chain. Recheck pending decisions before acting.

Orca's preamble forbids whatever the task does not allow, and ends a task that is only waiting for a review. So say what the agent may open and wait for, as the templates do. Name child worktrees after the part or slice, never after a role.

For another Coordinator, give the outcome and not your split. Put the file in [a folder of its own](mission.md#record), where its plan or notebook goes too, and keep it under 5,500 characters, so that a compaction brings it back whole.

```
You are the Coordinator of <part>. Open the coordination skill and take the role. You answer to me.
Outcome: <what must be true at the end, and how we will know>.
Mission: <its objective and what this part changes in it, or that the part exists only under Full Send>.
Known: <evidence, what is ruled out, paths>.
Project: <priorities and exceptions>.
Limits: <scope, spending, what to leave alone>.
Permissions: <normal usage, or Full Send on <subscription> until <date, time, zone>>.
You may open Workers and Helpers. Keep waiting for them, for your reviews and for your jobs. Report once, to me, when the part is validated or has to end.
```

For a Worker:

```
You are a Worker. Open the coordination skill. <Build or find out> <one observable outcome>, because <what it is for>.
Project: <priorities and exceptions>.
Inputs: <paths, revision>. Write only in <scope>. You may open Helpers.
Limits: <cap, what to leave alone>. Push nothing.
Done when <check passes, or the question is answered with evidence>.
Raw outputs and failed runs go in <folder>.
```
