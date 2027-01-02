# Expand and trim

Start with a working superset and cut it down, when that gets **one accepted outcome** sooner than building up. Whoever holds the plan may choose it for an extraction or migration with hidden dependencies, or when two slices in a row rediscover the same setup. Prefer independent slices when failures are local, the boundary is already cheap to test, or the larger copy would be hard to isolate or undo. The unit is one observable flow, and the acceptance criteria stay fixed.

1. **Set the comparison.** Name the finish line, the incremental alternative, a rollback point and a cap on expansion and cleanup. Define a healthy case, a failure that must still be rejected, and a new input reserved for the trimmed result. Leave inputs reserved for a decisive comparison untouched.
2. **Expand once.** In an [isolated workspace](../coordination/orca.md#workspaces) bring in the dependencies of that flow. Exercise the actual consumer with the old source unavailable, and check outputs and failure reasons independently, because a copy can reproduce the original bug or go stale unseen. If the flow fails, isolate the first divergence or roll back at the cap.
3. **Trim by group.** Save the working version. Remove a coherent group and rerun the same checks. Restore failed or uncertain cuts, and split a failed group if the next test is worth it. Check the combined cuts and the reserved input: two pieces can each look redundant while one is required. Remove a process step only when something else detects the same failure and triggers the same action.
4. **Decide.** Compare total time through acceptance, usage, retries, review, cleanup and regressions, abandoned attempts included, and time to first working flow apart. If the comparison is historical or unmatched, report feasibility and uncertainty. Stop when further cuts change no decision.

Only the trimmed, verified result goes to the [diff review](../review/SKILL.md#before-a-change-lands).
