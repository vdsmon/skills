# Working with Orca

Do quick checks inline. Use only Orca for crew delegation on every host, including helpers and reviews. Follow the installed orchestration guide and the dispatch's caller instructions. An Orca chat normally carries its own identity. Use an explicit `--from` when the dispatch requires it. If Orca is unavailable, name the blocked delegation and continue independent inline work. A guide or available worker grants no authority.

## Dispatch

Check current subscription usage when exposed, before dispatch or fallback. Missing or stale data means unknown. Never launch a model just to test quota. Prefer subscriptions and keep the most expensive model out of bulk work. Paid work needs scoped approval for one measurement first, then approval for the remainder at measured cost.

Match the model, reasoning effort and parallelism to observed capability, cost, uncertainty and consequences of error. Resolve model IDs with `crew model <family> <alias>`. Keep independent reads in the current workspace. Isolate independent writers with `--worktree new-child` and respect the authorized writer count. Give each worker one outcome, a brief path, inputs, write scope, limits and what to return. Record Run, dispatch, workspace and expected wake in the existing record. Reuse the Run. On Codex, use the installation's hook trust decision. Report a real trust prompt with the session that needs `/hooks`.

End the turn when only a confirmed wake remains. Never poll Orca, by hand or by script, for mail or for a worker's status: Orca wakes you, and a script that reads your mail hides it from you. This holds for everyone, helpers included. To follow a job that cannot wake you, use an [operational helper](#operational-helpers) instead of checking it yourself. The pull request card in the opening chat is for Victor and does not wake you.

## Operational helpers

An operational helper is a small Orca worker that runs or watches one thing so its caller stays free: a long command, a wait, a monitor, a health check or the heartbeat of a long job. The Architect may start one when needed, and a worker when its dispatch allows it.

- **Need.** When the host wakes you from a background command, as Claude Code does, use that for a plain wait such as `gh pr checks <n> --watch`. Start a helper when a wait would hold your turn or someone must read what comes back. Give related signals to one helper.
- **Model.** The lightest that can do it, at low effort: `claude haiku` or `gpt luna`, else `gemini hydrogen`. A model Victor or the brief names wins.
- **Brief.** Name the job, what counts as healthy, the end condition, a deadline and the exact observer command.
- **Observer.** Watch the job from a separate process, so that ending the watch never touches the job. Run every observer under the deadline, with its output in a file, as in `timeout -k 30s 15m gh pr checks <n> --watch > <file>`. Exit 124 means the deadline came first, and 137 that the observer also had to be killed for not stopping. When the job exposes only a state to read, such as a progress counter, the observer is a loop inside one command. It is spaced to match how fast the job moves and also exits when progress stalls for the time the brief sets. Never spend one model turn per check.
- **Long command.** When the helper must also start the job, it runs the brief's exact command detached, with output in a file, then observes that process and file. Never put the job itself under `timeout`, which would kill it.
- **Report.** It stays silent while healthy, except for passive `task-update` notes. It sends one `worker_done` with the evidence at the end condition, the first anomaly or the deadline, and that wakes you. At the deadline, forced or not, it gives the last state it saw, when it saw it and how to find the job, and says that the state since then is unknown. Watching longer is a new decision, never an automatic renewal.
- **Limits.** It runs only what the brief names, and the only thing it may end is its own observer. Repairs, retries, stopping the job and approvals stay with the caller.

Helpers of any kind push nothing and start no other agents. Settle yours before you report your own work done.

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
