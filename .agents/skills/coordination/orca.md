# Working with Orca

For every role, on every host. Delegate only through Orca, reviews and helpers included. Its native `orchestration` and `orca-cli` skills say how the commands work. Whom to start, how many and with what limits comes from these guides, even where a native one differs: its "about 4 at once" sizes one start command, so start the next group right after it. Pass `--from` only when your dispatch does. If Orca is unavailable, name the blocked delegation and continue independent work inline.

## Dispatch

- **Usage.** Check `orca account list --json` before a dispatch or fallback. Missing or stale data means unknown. Never run a model just to test quota. Normal usage leaves room for Victor's other sessions on the same subscription. Only [Full Send](mission.md#protocols) may run one dry.
- **Paid work.** It needs Victor's approval for one measurement first, then for the remainder at the measured cost. Keep the total spent in the plan or notebook.
- **Expiry.** Work outlives the permission it started under. If a Worker or a job may still run at that [date](mission.md#protocols), set a wake for then and stop what is no longer covered, results saved.
- **Workspace.** Independent reads share the current one. Each independent writer gets its own with `--worktree new-child`. Reuse your Run.

End the turn when only a confirmed wake remains. A script that polls for mail or a worker's status hides the mail from you. The pull request card in the chat is for Victor and does not wake you.

## Long jobs

Every job that outlasts your turn has one named watcher, who will notice its end, its failure and a stall.

Start it yourself with `"<skill-base-dir>/scripts/job.py" start <command>` (a compound one as `sh -c '...'`), which gives it a process of its own, and watch it with `job.py wait <folder> --stall <minutes>`, set from how often it writes to its log. The wait ends with the job's own exit status, or with 75 when the log has not grown for that long, and then leaves the job running. Look before you act on a 75: buffered output or a machine that slept also looks like a stall. If the job is healthy, watch again with a larger number.

The watcher is a background command on a host that wakes you from one, as Claude Code does. Otherwise, or when someone must read what comes back, it is a [Helper](worker.md#helpers). If you may not open one, ask your caller to watch.

## Crew Assistant

A live Orca bot that reaches Victor away from this chat. Only the Coordinator who talks with him uses it, and only under a [protocol](mission.md#protocols), with `orca orchestration send --to 'bot:Crew Assistant' --type <type> --subject '<subject>' --body-file <file> --json`. It knows a Coordinator as an Architect, so send these subjects word for word, each once:

- `Register architect` (`handoff`) per session or Run. Name both and the record to route only to you.
- A `question` for his decision or input. Include budget left.
- `Architect round ended` (`handoff`) at mission end or a stall without wake or open question.

Tell it if he replies in the chat. Check a relayed answer with `orca bot item show <n> --json` and anything newer. If a send fails, say so in the chat. If Orca says the bot ended its turn without answering, look for the message ID in `orca bot item list --bot 'Crew Assistant' --all --json` before you mention it: in an item, the question is with him there. Otherwise it stands only in the chat.

## Resume

- On a wake, compaction or handoff, compare your assignment and newer instructions with the live commits, artifacts, workers, jobs, messages and gates. Where a notebook or summary disagrees, the live state wins: correct the note. On a routine wake check only what changed.
- Tell a stop from a step that was only waiting for something. If that has arrived, go on.
- Apply each verified answer and result once, by ID and revision. Preserve healthy work and its wake.
- Orca reports a worker that ends its turn without `worker_done` once. It may be waiting for its own timer or Workers. If that wake is real, leave it alone and set a later check of your own, because Orca stays silent about it from then on.
- Before a retry, inspect the dispatch **and** any job it launched. Orca can resume a quota-limited worker. Confirm that it settled, or get a stopped receipt from `orca orchestration worker-stop --dispatch <id>`, account for partial outputs and spend, then replace only unfinished work. If uncertain, hold the retry. A preferred provider that recovers gets new work.

## Workspaces

Keep the card's name, comment and status current. Mark it unread only when it needs Victor, and link its pull request with `orca reference add`. When a child is paused on purpose, say in its comment whether its branch is local-only or which draft pull request holds it.

When the chat lives in a repository's main workspace, keep it there and change the code in a child worktree. Once its work is in the base, stop any watcher on that pull request, remove the clean child and its branch from the parent (`orca worktree rm` with `--delete-branch`) and check in Git that worktree and branch are gone. If that is left to Orca's cleanup, say it is pending.

On handback verify the report, commits, artifacts and costs, address its suggestions and release the worker as its receipt says. Clean up what you own at handoff and completion, and leave active work and explicit holds:

- **A child.** Check tracked, untracked and ignored files. Preserve evidence and a recoverable revision outside it, and verify that they read back. Remove it only if its work landed, was preserved or was explicitly dropped.
- **A temporary project you created.** Once `orca project setups --json` shows that nothing else uses it, run `orca project setup-delete --setup <id> --host <host>`.

Never force a cleanup or infer ownership from a name.
