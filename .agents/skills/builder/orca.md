# Working with Orca

Do quick checks inline. Use only Orca for crew delegation on every host, including helpers and reviews. Follow the installed orchestration guide and the dispatch's caller instructions. An Orca chat normally carries its own identity. Use an explicit `--from` when the dispatch requires it. If Orca is unavailable, name the blocked delegation and continue independent inline work. A guide or available worker grants no authority.

## Dispatch

Check current subscription usage when exposed, before dispatch or fallback. Missing or stale data means unknown. Never launch a model just to test quota. Prefer subscriptions and keep the most expensive model out of bulk work. Paid work needs scoped approval for one measurement first, then approval for the remainder at measured cost.

Match the model, reasoning effort and parallelism to observed capability, cost, uncertainty and consequences of error. Resolve model IDs with `crew model <family> <alias>`. Keep independent reads in the current workspace. Isolate independent writers with `--worktree new-child` and respect the authorized writer count. Give each worker one outcome, a brief path, inputs, write scope, limits and what to return. Record Run, dispatch, workspace and expected wake in the existing record. Reuse the Run. On Codex, use the installation's hook trust decision. Report a real trust prompt with the session that needs `/hooks`.

End the turn when only a confirmed wake remains. Never poll or run a watch script. In Claude Code use a background command for long jobs or checks such as `gh pr checks <n> --watch`. On hosts where that holds the turn, give the wait to an authorized Orca worker on a small available model. The pull request card in the opening chat is for Victor and does not wake you.

## Resume

- On wake, compaction or handoff, compare original instructions and newer interventions with live commits, artifacts, workers, messages, gates and remaining limits. On routine wakes check only changes. A summary, role or receipt never grants permission.
- Honor stops immediately. Separate a decision awaiting approval from a pending prerequisite. Apply each verified answer and result once by ID and revision. Preserve healthy work and its wake. Keep chat-bound replies with their owner until transfer is verified.
- Before retrying, inspect the dispatch **and** any job it launched. Orca can resume a quota-limited worker. Confirm settlement or `orca orchestration worker-stop --dispatch <id>` with a stopped receipt, account for partial outputs and spend, then replace only unfinished work. If uncertain, hold the retry. Silence proves nothing. Route new work back to a recovered primary without interrupting healthy workers.

## Independent review

From the coordinator's Orca workspace, `crew review` starts a fresh reader of a snapshot and returns its folder. Record it and end the turn. When Orca wakes you, run `crew review collect <folder>` and read the saved answer and any reminder. Exit 5 means wait for the next wake, including after a fenced quota fallback. Exit 3 means no eligible family remains. Hold the gate and tell Victor. On other errors inspect the receipt and dispatch before retrying. Use `crew review follow-up <folder> <question-file>` for a clarification, never as a second independent opinion.

The command excludes the plan holder or the families in the diff's commit trailers. Add `--wrote <family>` for every other contributing family, including previous holders. Method and analysis reads need every writer named explicitly. `--wrote` and `--exclude` take a model family (`claude`, `gpt`, `gemini`) or an agent ID (`claude`, `codex`, `antigravity`). Use `--exclude` for a known unavailable or otherwise ineligible family. Never relax independence for quota. To override review defaults set `REVIEW_MODEL` for Codex, `REVIEW_CLAUDE_MODEL` or `REVIEW_ANTIGRAVITY_MODEL` and optionally `REVIEW_<AGENT>_EFFORT` with the agent in uppercase. Use the same overrides at collection for fallback. An agent is passed over when Orca lists no model for it and no override names one, or when its model comes from a writer's or excluded family.

## Workspaces

Before creating a child or temporary project, record the purpose, need for isolation and retirement condition. Prefer private scratch for temporary data. Reuse the project where possible. Save host, path, revision and exact workspace or setup ID.

Use the display name from `orca worktree show --worktree current --json` when speaking to Victor. Set it with `orca worktree set --worktree <exact selector> --display-name "<name>" --comment "<where it stands>" --workspace-status <todo|in-progress|in-review|completed>`. Keep comment and status current. Mark it `--unread` when it needs him. Link a pull request with `orca reference add <URL> --worktree <exact selector>`.

When the chat lives in a repository's main workspace, keep it there and make the change in a child worktree. After its merge, confirm the work is in the base, stop any watcher still on that pull request and remove the clean child from its parent with `orca worktree rm --worktree "id:<child id>" --delete-branch`. Then check in Git that the worktree and branch are gone. When the pull request's own worktree hosts the chat, leave it to Orca's cleanup and say it is pending. When a child is paused on purpose, say in its comment whether its branch is local-only or which draft pull request holds it.

On handback verify the report, commits, artifacts and costs. Address suggestions and release settled workers, following the receipt for kept-open workers. Reconcile owned work at handoff, completion and round end, including helpers outside a plan. Keep active work, explicit holds and uncertain ownership intact with a reason and next check.

1. Check tracked, untracked and ignored files. Preserve evidence and a recoverable revision outside disposable checkouts. Verify recovery. Remove only authorized children whose work landed, was preserved for permitted disposal or was explicitly dropped. Respect stricter branch and plan rules.
2. For a temporary project you created, match ID, host and path in `orca project setups --json`. Check remaining workspaces, sessions and shared use. With removal authorized and only the idle disposable setup left, use `orca project setup-delete --setup <id> --host <host>`. Preserve blocking saved workspace details and report the blocker. Never force cleanup or infer ownership from a name or hidden state.
3. Verify removal and readability of preserved artifacts. Record what remains.

## Other chats

Find a chat with `orca agent list --json` or `orca search "<distinctive phrase>"` and read it with `orca agent read <orca session id> --json`. When authorized, use `orca orchestration send --to orca_session_id:<id> --type question` (or `handoff`) with `--subject` and `--body-file`. Use mail instead of terminals. Name the chat reached. Unthreaded status alone does not wake the recipient.
