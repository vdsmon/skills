# Workers and scrutiny

## Models

`crew model [family] [alias]` resolves current model IDs and efforts. Aliases are `claude` opus, fable, sonnet, haiku; `gpt` astra, sol, terra, luna; `gemini` neon, carbon, helium, hydrogen. Victor's session overrides win.

- **Heavy implementation or deep refactor.** `claude opus`, or `gpt astra` for a well-bounded slice.
- **Premortem.** `crew review premortem` attacks the premise from primary artifacts (code, notebooks, run outputs) before a big cycle or an open strategic question. It picks `claude opus` first, or `gpt astra` when `--wrote` names Claude.
- **Blind review.** `crew review diff|plan|grilling|method|analysis` with `--wrote <claude|gpt|gemini>` for each author. Only a non-author family reads.
- **Bulk checks, quick probes.** `claude haiku`, `gpt luna` or `gemini hydrogen`.
- **Waits, monitoring, health, heartbeats.** An [operational helper](../../builder/orca.md#operational-helpers).

## Effort

- `low`, `medium`: waits, mechanical transforms, objective probes, routine checks.
- `high`: scoped production code, standard reviews, focused audits.
- `xhigh`, `max`: critical architecture, hard authoring, ambiguous investigations, deep premortems.

## Delegation

- Delegate only through Orca, following its orchestration guide and the [shared rules](../../builder/orca.md).
- Say in each builder's dispatch that it may start operational helpers. Orca's preamble forbids helpers the task does not allow.
- Run independent reads in `current` and up to about four independent writers in `--worktree new-child`.
- Keep display names, comments, status and PR links current. Use display names with Victor. Architect is unique per line of work; workers are builders, reviewers or adversaries, so name child worktrees after the slice or task, never "Architect".
- Check exposed quota, never by probing models. Prefer subscriptions. Paid work needs approval for one measurement, then for the rest at measured cost.
- Fence an interrupted worker with `worker-stop` before a fallback. Preserve evidence before retiring clean disposable children.
- End the turn when only confirmed wakes remain. Never poll.

## Briefs

Send the brief by path. Commits end with `Agent: <model-family>`.

```
Build <one observable outcome>, because <what it is for>.
Inputs: <paths, revision>. Write only in <scope>.
Limits: <cap, what to leave alone>. Push nothing.
Done when <check passes>. Raw outputs and failed runs go in <folder>.
Report commits, test output, judgment calls and anomalies.
```

After a result, brief an adversary without your reasoning.

```
Challenge <claim with counts> against <raw outputs> and <producing code>.
Look for leaks, selection bias, bugs, noise and rival explanations.
Report each with evidence and a cheap distinguishing test, or what you checked and found sound.
```

## Open when needed

- [Independent review](review.md) to start, collect or take over a `crew review`, or to choose its reader.
- [Autonomous mode and notifications](autonomous.md) only when running unattended or beside other Architects.
