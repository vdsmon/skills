# Working with Orca

For every role, on every host. Delegate only through Orca, reviews and helpers included. Its orchestration guide and your dispatch say how the commands work. Whom to start, how many and with what limits comes from the crew, even where that guide differs. Its "about 4 at once" sizes one start command: start the next group right after it. Pass `--from` only when your dispatch does. If Orca is unavailable, name the blocked delegation and continue independent work inline.

## Dispatch

- **Usage.** Check `orca account list --json` before a dispatch or fallback. Missing or stale data means unknown. Never run a model just to test quota. Normal usage leaves room for Victor's other sessions on the same subscription. Only [Full Send](mission.md#protocols) may run one dry.
- **Paid work.** It needs Victor's approval for one measurement first, then for the remainder at the measured cost. Keep the total spent in the plan or notebook.
- **Expiry.** Work outlives the permission it started under. If a Worker or a job may still run at that [date](mission.md#protocols), set a wake for then and stop what is no longer covered, results saved.
- **Workspace.** Independent reads share the current one. Each independent writer gets its own with `--worktree new-child`. Reuse your Run.

End the turn when only a confirmed wake remains. Never poll Orca, by hand or by script, for mail or for a worker's status: Orca wakes you, and a script that reads your mail hides it from you. The pull request card in the chat is for Victor and does not wake you.

## Long jobs

Every job that outlasts your turn has one named watcher, who will notice its end, its failure and a stall.

Start it yourself with `crew job start <command>` (a compound one as `sh -c '...'`), which gives it a process of its own, and watch it with `crew job wait <folder> --stall <minutes>`, set from how often it writes to its log. The wait ends with the job's own exit status, or with 75 when the log has not grown for that long, and then leaves the job running. Look before you act on a 75: buffered output or a machine that slept also looks like a stall. If the job is healthy, watch again with a larger number.

The watcher is a background command on a host that wakes you from one, as Claude Code does. Otherwise, or when someone must read what comes back, it is a Helper. If you may not open one, ask your caller to watch.

## Operational helpers

A Helper is a small Orca worker that runs or watches one thing so its caller stays free. The Architect or a Driver starts one when needed, a Worker when its dispatch allows it.

- **Model.** The lightest that can do it, at low effort: `claude haiku` or `gpt luna`, else `gemini hydrogen`. A model the brief names wins.
- **Brief.** Name the job, what counts as healthy, the end condition, a deadline and the exact command to run or observe with.
- **Observer.** A process apart from the job, so that ending the watch never touches it. Only the observer runs under the deadline, with its output in a file: `timeout -k 30s 15m gh pr checks <n> --watch > <file>`. Exit 124 or 137 comes from that `timeout`, unless `crew job wait` printed it as the job's own. When there is only a state to read, such as a progress counter, the observer is a loop inside one command, spaced to match how fast the job moves, that also exits when progress stalls.
- **Report.** Stay silent while healthy. Send one `worker_done` with the evidence at the end condition, the first anomaly or the deadline. At the deadline give the last state seen, when, and how to find the job, and say that the state since then is unknown.
- **Limits.** Run only what the brief names, end only your own observer, push nothing and start no other agents. Repairs, retries, stopping the job and approvals stay with the caller, who settles its Helpers before reporting.

## Crew Assistant

For the Architect, [under a protocol](mission.md#reach-victor). Check a relayed answer with `orca bot item show <n> --json` and anything newer. If a send fails, say so in the chat. If Orca says the bot ended its turn without answering, look for the message ID in `orca bot item list --bot 'Crew Assistant' --all --json` before you mention it: in an item, the question is with him there. Otherwise it stands only in the chat.

## Resume

- On a wake, compaction or handoff, compare your assignment and newer instructions with the live commits, artifacts, workers, jobs, messages and gates. Where a notebook or summary disagrees, the live state wins: correct the note. On a routine wake check only what changed.
- Tell a stop from a step that was only waiting for something. If that has arrived, go on.
- Apply each verified answer and result once, by ID and revision. Preserve healthy work and its wake.
- Orca reports a worker that ends its turn without `worker_done` once. It may be waiting for its own timer or Workers. If that wake is real, leave it alone and set a later check of your own, because Orca stays silent about it from then on.
- Before a retry, inspect the dispatch **and** any job it launched. Orca can resume a quota-limited worker. Confirm that it settled, or get a stopped receipt from `orca orchestration worker-stop --dispatch <id>`, account for partial outputs and spend, then replace only unfinished work. If uncertain, hold the retry. A preferred provider that recovers gets new work.

## Workspaces

Call a workspace by its display name when speaking to Victor (`orca worktree show --worktree current --json`). Set it with `orca worktree set --worktree <exact selector> --display-name "<name>" --comment "<where it stands>" --workspace-status <todo|in-progress|in-review|completed>` and keep it current. Mark it `--unread` only when it needs him. Link a pull request with `orca reference add <URL> --worktree <exact selector>`. When a child is paused on purpose, say in its comment whether its branch is local-only or which draft pull request holds it.

When the chat lives in a repository's main workspace, keep it there and change the code in a child worktree. Once its work is in the base, stop any watcher on that pull request, remove the clean child from its parent with `orca worktree rm --worktree "id:<child id>" --delete-branch` and check in Git that worktree and branch are gone. When the pull request's own worktree hosts the chat, leave it to Orca's cleanup and say it is pending.

On handback verify the report, commits, artifacts and costs, address its suggestions and release the worker as its receipt says. Clean up what you own at handoff and completion, and leave active work and explicit holds:

- **A child.** Check tracked, untracked and ignored files. Preserve evidence and a recoverable revision outside it, and verify that they read back. Remove it only if its work landed, was preserved or was explicitly dropped.
- **A temporary project you created.** Once `orca project setups --json` shows that nothing else uses it, run `orca project setup-delete --setup <id> --host <host>`.

Never force a cleanup or infer ownership from a name.

To write to a chat outside your Run, use mail and not its terminal: `orca orchestration send --to orca_session_id:<id> --type question` or `handoff`. Status alone does not wake it.
