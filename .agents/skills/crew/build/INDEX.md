# Build

"You" here is whoever holds the change, the Architect or a Driver.

## Risk path

Take the highest risk that applies and reassess when scope changes.

- **Direct.** One to three files, local, reversible, clear behavior. Skip the plan. Edit inline only when the edit and its focused tests are quick together, otherwise brief one Worker. Before pushing logic, scripts or hooks, run one combined `crew review diff` against a purpose file holding one sentence.
- **Planned.** Everything else, including more than three files, several Workers, new architecture, persisted state or a migration, a shared contract, external or paid effects, or a second repair in one spot. Write the [plan](plan.md). An Architect whose design turns on choices only Victor can make runs `/grilling` with him first.

## Execution

- Once per change, even a small one, ask before you accept it whether [anything can move up the pyramid](../../pyramid/SKILL.md). Make a move that fits the work you own and name any other. Finding none is fine.
- Follow the target repository's guide for branches, tests and delivery.
- For a coupled extraction or migration, consider [expand and trim](../research/expand-and-trim.md).
- [Hand over](../delegation.md) independent changes as disjoint vertical slices in child worktrees. Have a Worker run the combined checks unless they are quick.
- What the work leaves unneeded goes, every trace, by the [removal guide](../../prune/removal.md). Name uncertain or unrelated leftovers and leave them. When they add up, suggest `/prune`, a sweep that only Victor starts.

## Review before pushing

- **An independent reader looks for defects.** Run `crew review diff <plan-or-purpose-file> <repo> <base> <head>` on the combined committed diff, with a fresh reader from a family that wrote none of it, and [collect the answer](../review.md) when Orca wakes you.
- **You judge what that reader cannot:** coherence, interfaces, growth and fit with the mission. Start from `git diff --stat <base> <head>`. For whatever grew most, cut it or know why it is worth keeping. Read what is decisive, such as a shared contract, a risky path or whatever a report calls surprising, and leave the rest to the reader.

For a plan or a diff, weigh each blocker before fixing anything. Write one line on whether the failure was seen or derived, where else the mechanism lives and whether a fresh design would keep the fix. Fix real defects. Record each decline and its reason under `Accepted trade-offs` in the plan or purpose file. Only a change to the objective, criteria or limits goes up in the reader's words, from Driver to Architect or Architect to Victor.

**Normally one or two reads, at most three per plan or diff.** Stop when there is nothing to fix. Check fixes yourself. Get another read only if a fix changes the design or you cannot prove it with your own check. That read covers only whether the fixes worked and what they broke. If the same spot needs another repair, redesign or cut it.

After the third read, verify the last fixes yourself and proceed with declines on record. Cut or redesign any part that still fails or that you cannot verify.

For a local fast-forward from another worktree, record reviewed and tested IDs separately. One authorized writer checks the target branch, clean checkout and unchanged base. If it moved, reassess and retest the combination. Run `git merge --ff-only --no-overwrite-ignore <tested-id>` and verify HEAD matches.
