# Expand and trim

Test whether starting with a working superset gets **one accepted outcome** sooner. The unit of expansion is one observable flow. Keep the question, permissions and acceptance criteria fixed.

Consider this for a transplant, extraction or migration with hidden dependencies, or when two consecutive slices rediscover the same setup or dependencies. In engineering only the Chief can choose this tactic. Use a disposable worktree. Only the trimmed, verified result goes to combined diff review. Prefer independent slices when failures are local, the boundary is already cheap to test, or the larger copy would be hard to isolate or undo.

1. **Set the comparison.** Name the same finish line for both routes, the current incremental alternative, a rollback point and a cap on expansion and cleanup. Define a healthy case, a failure that must still be rejected and a new input reserved for checking the trimmed result. Keep inputs reserved for a decisive comparison untouched.
2. **Expand once.** In an [isolated workspace](../builder/orca.md#workspaces) bring in the bounded set of dependencies for that flow. Exercise the actual consumer with the old source unavailable. Check the outputs and failure reasons independently. A copy can reproduce the original bug. If the full flow fails, isolate the first divergence or roll back at the cap.
3. **Trim by group.** Save the working version. Remove a coherent group and rerun the same checks. Keep a cut only when its obligations still hold. Restore failed or uncertain cuts. Split a failed group if the next test is worth it. Check the combined cuts and the reserved case. Two pieces can each look redundant while one is required. Keep required checks. Removing a process step needs permission and demonstrated full redundancy, including what it detects and what action follows.
4. **Decide.** Compare total elapsed time through acceptance, usage, retries, review, cleanup and regressions. Record time to first working flow separately. Count abandoned attempts. If the comparison is historical or unmatched, report feasibility and uncertainty. Expand again only against a new bottleneck. Stop when further cuts have no decision value.

Example. Preparation and rehearsal use overlapping subsets of submit. Try the installed preparation → rehearsal → submit flow with the old checkout unavailable. Preserve a healthy package and a known refusal. Remove an optional asset family, recheck both cases, then change a valid input. If the package still looks identical when it should change, investigate a stale copy before claiming success.

## Evidence and limits

[Automated Software Transplantation](https://earlbarr.com/publications/autotransplant.pdf) combines extracting executable behavior with tests to minimize and integrate it. [Delta debugging](https://www.st.cs.uni-saarland.de/publications/files/zeller-tse-2002.pdf) motivates testing removals in groups and refining failures. Its original predicate preserves a failure. Here the predicate must preserve a contract. A locally minimal result need not be globally smallest.

[Generality and reduction in software debloating](https://qixin5.github.io/files/pdf/research/ase22studying.pdf) shows why passing the inputs used to trim can hide losses on other inputs. None of these results establishes which route reaches this project's checkpoint sooner.
