---
name: research
description: Answers an open question with evidence, by the cheapest observation that separates the explanations. Use when looking for a cause that is not obvious, comparing candidates, running experiments, evals or ablations, deciding whether a result justifies adoption, or extracting something with hidden dependencies. Not for looking up a fact.
---

# Research

Seek the cheapest observation that separates competing explanations. Before a probe, name the prediction, the rival explanation and what would stop the line. One agent can do this alone. When a question needs several, [coordinate it](../coordination/SKILL.md).

## Guardrails

- Separate development inputs from unseen ones. Reused cases are exploratory.
- Measure at the real consumer or label the proxy unvalidated.
- Count every planned attempt in the denominator, including failures, timeouts, refusals and runs that never started.
- Report every floor separately. No aggregate gain offsets a missed floor.
- Tie each call to raw artifacts, revision, counts, spread or uncertainty, and an example someone can inspect. Date corrections and keep reruns separate.

## Acting on a result

When much will be built on a result or undoing it is costly, first get a `premortem` from [someone who shaped none of it](../review/SKILL.md). Adoption is a decision, even when a verified change is locally reversible: settle it by [who may decide what](../coordination/mission.md#decide).

## Course correction

Reassess the route only at these points. Skip routine updates when the course holds.

- **Structural gates.** Before a costly run or large batch, and when closing a hypothesis or batch.
- **Reactive tripwires.** A refuted hypothesis, a second repair in one spot, two consecutive iterations without end-to-end gain, effort out of proportion to the decision, or Victor questioning a premise.

Pivot only on a new observable fact, as deep as it reaches: another harness, worker or model, a better proxy or technique with the same guarantees, or a better line within the same objective and floors.

## Open when needed

- [Lean notebook](notebook.md) to start or resume a question.
- [Decisive comparison](confirm.md) before a run that could settle adoption or rejection.
- [Expand and trim](expand-and-trim.md) for coupled work with hidden dependencies.
- [Long jobs](../coordination/orca.md#long-jobs) for a run that outlasts your turn.
