# Build

"You" here is whoever holds the change, normally a Coordinator.

## Risk path

Use the highest risk. Reassess when scope changes.

- **Direct.** One clear, bounded, local, reversible change one writer can verify as a whole. Skip the plan. Edit inline only if the edit and focused tests are quick together. Otherwise brief one Worker. Logic, scripts and hooks still get a [diff review](../review/SKILL.md#before-a-change-lands), with a one-sentence purpose file.
- **Planned.** [Plan](plan.md) everything else, including coupling that needs coordination, multiple Workers, new architecture, persisted state, migrations, shared contracts, paid or external effects, or a second fix in the same spot. For design choices only Victor can make, the Coordinator who talks with him runs `/grilling` first.

## Execution

- **Show him early.** When only Victor can judge the result, as with a game or a look, show him the first version he can react to, before polish and review, and a few options side by side while the direction is open.
- **Parallel vertical slices.** [Hand over](delegation.md) independent changes, one writer and child worktree per slice, as many at once as quota and your reading of their work allow. Have a Worker run the combined checks unless they are quick.
- **Fitting tools.** When the project lacks a check or workflow the work needs, [build or adopt it](../onboarding/tools.md) unprompted.
- For a coupled extraction or migration, consider [expand and trim](../research/expand-and-trim.md).
- Once per change, even a small one, check before accepting it whether [anything can move up the pyramid](../pyramid/SKILL.md). Make a move that fits the work you own and name any other. Finding none is fine.
- Follow the target repository's guide for branches, tests and delivery.
- What the work leaves unneeded goes, every trace, by the [removal guide](../prune/removal.md). When unrelated leftovers add up, suggest `/prune`, a sweep that only Victor starts.

## Landing

Get the [diff review](../review/SKILL.md#before-a-change-lands) of the combined committed change first. Someone who owns a part lands only if the brief says so, because the Coordinator who talks with Victor first judges how the parts fit together.

For a local fast-forward from another worktree, record reviewed and tested IDs separately. One authorized writer checks the target branch, clean checkout and unchanged base. If it moved, reassess and retest the combination. Run `git merge --ff-only --no-overwrite-ignore <tested-id>` and verify HEAD matches.
