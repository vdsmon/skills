# Ship and close

Write shipping as the final work item for the target repository. Follow its branch, test, push, review and installation rules. Where it requires a direct push, verify the remote commit and perform the required post-push steps. Where it uses pull requests, include checks, merge and any post-merge work. Respect all separate approvals.

Run combined checks, read every diff and run `crew review diff <plan.md> <repo> <base> <head>` on the combined commits before pushing. Follow [review and collection](../builder/orca.md#independent-review) and [weigh blockers](../chief-engineer/SKILL.md#review-before-pushing). Recheck changes and review the resulting combined diff. Only the Chief pushes.

Where applicable, open the pull request from your chat so Victor sees its CI card. Link the workspace, wait for checks and reviews through the [Orca guide](../builder/orca.md#dispatch) and address failures. When Victor owns the merge, record `crew plans wait <plan.md> "Victor: the merge of #<n>" --agent <agent>`. Verify the actual state on wake. After merge run `crew plans go <plan.md> --agent <agent>` and finish shipping. If closed unmerged, ask him. Never merge without authorization.

## Close

After the last item, close unasked. A required run or merge keeps the plan open. An unrelated question or optional notice does not.

1. Record decisions and the builders' suggestions with dispositions where the project keeps them.
2. [Reconcile workspaces](../builder/orca.md#workspaces). Verify landing before removing plan-owned worktrees and branches.
3. Run `crew plans close <plan.md> done "<outcome and what remains>" --agent <agent>`. Resolve real waits and unfinished items first. Answer each printed prompt. For a lean plan without a page, say alignment was in chat.
4. Refresh any existing [page](page.md) to its final state. Give the stamp from the printed counts, for example `🚢 Shipped · 2 work items · 1 read · commit <sha>`. Use the pull request number where applicable.

When Victor drops a plan, use `dropped` instead. Keep unmerged branches and worktrees until Victor decides their disposition. Record the wait while that decision is pending.
