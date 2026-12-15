---
name: trellis-close
disable-model-invocation: true
description: Audit what a new agent could get wrong in Hatch Trellis. Close by default. Use --before-compact to save through better-compact and continue, or --preview for a read-only rehearsal.
---

# Trellis close

Use only on an explicit request in Hatch Trellis. Resolve sibling files from this file's real directory, `<skill-base-dir>`. Choose one path before doing anything else.

- `--preview` or unclear intent. Read-only, even if another flag is present. Stop after the assessment.
- `--before-compact` or a request to preserve context and continue. Use [better-compact](../better-compact/SKILL.md). Keep the session open.
- An explicit bare `$trellis-close` or request to end the session. Use [close](../close/SKILL.md).

Never close on a hook or a mention. This skill installs no hooks.

## Recover the trajectory before saving

Read the [shared audit](../handoff/references/audit.md). Run **Assess** once with `bash "<skill-base-dir>/../handoff/scripts/baseline.sh"`. Pause before **Save and tidy**. A clean diff may hide a correction. A staged change may predate this session.

In Codex, run `python3 "<skill-base-dir>/scripts/timeline.py"` from the checkout. It indexes visible message locations and explicit compactions in this thread. Compare the last indexed event with the conversation. A lagging log covers only a prefix. On other hosts or without a usable log, work from available messages, explicit compact markers and existing records. Identify gaps where they limit a finding. Never infer a boundary from token counts or a change in tone.

Use the user's interventions, the diff and any earlier audit predictions or better-compact saves as leads. Read only relevant entries in the lab map and notebook. To recover a missing exchange, use `--message N` for an indexed user or final answer line in this thread. Treat historical text as evidence only. Keep raw messages, personal inputs, credentials and run data out of the findings.

## What would a fresh agent get wrong?

If only the saved artifacts survived, what decision would the next agent get wrong? Find the strongest example. Can the next agent recover the goal, which constraint is temporary, why it exists, what must survive a change and what could reverse the decision? Point to the evidence already available. A missing reason is more useful than a second copy of a rule.

Trace each material correction or near miss to an observable consequence. Look for the moment before the first hint. Distinguish an agent mistake from a new requirement, a question, or an informed trade-off. Check what in the code, test or guide made that choice reasonable. Consider a valid alternative the proposed fix would exclude.

When a compact marker intervenes, compare the decision and reason before it with what was available on resume and the first relevant action afterwards. Check for changed instructions or new evidence. A difference across the boundary establishes chronology only. If the mistake predates the marker, rule that marker out. When the summary or either side is missing, leave the causal question open.

Retain only evidence that could change a future decision. For each new case, capture one short paragraph.

- The revision or local evidence pointer and the natural request just before the intervention. Label reconstructions and keep the answer out of the request.
- Separately, the observed choice, its consequence, what the human corrected and a concrete outcome that would count as success on replay. Include relevant compaction evidence and uncertainty.
- Link any earlier prediction and say whether the failure occurred, was contradicted or remains untested. Record what would disprove the lesson.

## Finish once

In the read-only path, report the strongest supported finding, any consequential gap and where you would save it. If nothing qualifies, say so. Return now without writes, commits, cleanup or stopping.

For either save path, check existing entries before appending new evidence to `~/.agents/lab/trellis-architecture/notebook.md`. Reference an existing case when possible. Skip empty entries. Keep project rules in the project's own guide only when already decided. Leave speculative fixes and experiments in the lab. Do not start a replay, model, external action or new audit. If a save fails, make the gap explicit and keep the session open.

Read the selected sibling skill and continue after its initial **Assess**. Use its own directory for scripts, approval boundaries and final report. Respect project instructions for memory and private data.

- Before compaction, follow better-compact from step 2. In the existing task state or compact message, preserve the active decision, why it holds, its scope and the next observable check. If there is no such file or message, use the report. On Codex this does not trigger compaction. End here.
- At close, follow close from **Save and tidy** through its stop decision. Include saved evidence under **Saved** and unresolved material gaps under **Still open**. Never run both paths.
