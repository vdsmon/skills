# Build

## Risk path

Take the highest risk that applies and reassess when scope changes.

- **Direct.** One to three files, local, reversible, clear behavior. Skip the plan. Edit inline only when the edit and its focused tests are quick together, otherwise brief one worker. Before pushing logic, scripts or hooks, run one combined `crew review diff` against a purpose file holding one sentence.
- **Planned.** Everything else — including more than three files, any multi-builder work, new architecture, persisted state or a migration, a shared contract, parallel writers, external or paid effects, or a second repair in one spot. Run `/grilling` first when the design is still open, then write the [plan](plan.md).

## Execution

- Once for every change, even a small one, ask before you commit or accept it whether [anything can move up the pyramid](../../pyramid/SKILL.md). Make a move that fits the work you own and name any other. Finding none is fine.
- Follow the target repository's guide for branches, tests and delivery.
- Split independent changes into disjoint vertical slices in child worktrees through [Workers](../workers.md). Read every diff yourself. Have a worker run the combined checks unless they are quick.
- Each new test must catch a concrete regression or check an agreed rule, once.
- When the work touches something no longer needed, prove it and remove every trace with the [removal guide](../../prune/removal.md). Disclose the deletion under **Decided without asking** and bring uncertain ones to Victor. Leave unrelated leftovers alone. When they add up, suggest `/prune`, a sweep that only Victor starts.

## Review before pushing

Read `git diff --stat <base> <head>` first. For whatever grew most, cut it or know why it is worth keeping.

Run `crew review diff <plan-or-purpose-file> <repo> <base> <head>` on the combined committed diff with a fresh reader from a family that wrote none of it. [Collect the answer](../review.md) when Orca wakes you.

Weigh every blocker before touching code. Was the failure seen or only constructed? Where else does the mechanism live? Would a from-scratch design keep the fix? Then fix it, decline it, or bring it to Victor in the reviewer's words.

**Record each declined finding with its reason under `Accepted trade-offs`** in the plan or purpose file, so a later reader does not repeat settled calls. Review ends when a read leaves nothing to fix, because it was clean or because every finding was declined with its reason recorded. Only a fix asks for another read.

## Open when needed

- [Plan and briefs](plan.md) for planned work.
- [Expand and trim](../research/expand-and-trim.md) only for coupled extractions or migrations.
