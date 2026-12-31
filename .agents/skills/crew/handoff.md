# Handoff

Keep the session by default, also across related missions. A compaction brings the role and the mission back, while a handoff loses whatever nobody wrote down. Start a fresh owner only when the next mission needs little of this context, when this session keeps failing in judgment and you can point to where, or when Victor asks. One owner at a time holds a mission or a front.

## Handing off

1. Stop at a clean point. Bring the [mission record](mission.md#record) and the plan or notebook up to date, so that they stand alone.
2. Write a checkpoint beside the record with what neither it nor the live state shows:
   - **Open questions**, with their message IDs, and the next check.
   - **Waits that die with this session.** Each background command or timer still running and what it waits for, or that there are none. Say when a job itself runs here, because closing the session kills it.
   - **This session.** The harness and session ID when `crew role status` prints one (add `--agent <harness>` if it finds more than one), plus the Orca session ID and title of a chat or the terminal handle of a terminal agent (`orca agent list --worktree current --json`, `orca terminal list --worktree current --json`).
3. Start the successor in this workspace with `orca agent launch --agent <id> --prompt "<prompt>" --json`. The prompt makes it the Architect of this mission, names the `crew` skill, the record, the checkpoint and this guide, says which language to use with Victor from the first message, and identifies this session as the one to retire.
4. Once the prompt is delivered, stop ordinary work so nothing is done twice, but stay available. If the successor fails before it confirms ownership, check what it did, take the work back and, under a protocol, register again. Once it confirms, run `crew role clear` and only forward what arrives. When the jobs and replies it named have settled, report that with `orca orchestration send --type handoff` as your last act.

**A Driver** hands off through its [report](driver.md#report), because only the Architect opens the next one. It opens nothing new, lets its Workers settle and does steps 1 and 2, with its brief as the record. Its `worker_done` says that the front is unfinished and names the checkpoint, which goes to a new Driver with the same brief and this guide.

## Taking over

A new Driver does steps 2 and 3, because the old one has settled.

1. Speak to Victor in the recorded language from your first message.
2. Run `crew role set` for your role with the same mission file, and your own dispatch if you are a Driver. An Architect also binds the recorded Run, if any, with `orca orchestration run-use --id <run>` and, under a protocol, [registers](mission.md#reach-victor), naming the previous registration and its open questions. Then [check the live state](orca.md#resume) against the files.
3. Move what is tied to the old session. For each recorded wait, read the result if it finished, or start your own wait on the same job. Never start the job twice. Two things cannot move: a job that runs inside that session, and a reply still to come to its Orca ID or handle, unless you verify its transfer to you.
4. Check that the recorded Orca ID or handle is still the old owner. If it is idle and nothing is left there, retire it now without a message, because a message wakes it. Otherwise confirm ownership with `orca orchestration send --type handoff`, name what is left and ask it to report when that settles. Its report wakes you, and then you retire it.

To retire it, run `crew role clear --session <harness> <id>` if a harness session ID was recorded. Then:

- **Terminal:** `orca terminal close --terminal <handle> --tab --json`. Drop `--tab` when the tab holds other panes.
- **Chat:** Orca's CLI cannot close one. Mark it with `orca chat rename --session <id> --name "Handed off: <title>"`, confirm ownership to it if you have not, and ask Victor once to close that tab. Never report it as closed.
