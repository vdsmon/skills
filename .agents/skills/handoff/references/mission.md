# Handing off a mission

For a session that [coordinates](../../coordination/SKILL.md) a mission or a part of one. It adds to the [handoff steps](../SKILL.md#the-four-steps) what a change of owner needs.

Keep the session by default, also across related missions. A compaction brings the role and the mission back, while a handoff loses whatever nobody wrote down. Start a fresh owner only when the next mission needs little of this context, when this session keeps failing in judgment and you can point to where, or when Victor asks. One owner at a time holds a mission or a part.

## Handing off

1. Stop at a clean point. Bring the [mission record](../../coordination/mission.md#record) and the plan or notebook up to date, so that they stand alone.
2. Write the handoff with the folder of that record as the state dir. Under **Pending** add what neither those files nor the live state shows:
   - **Open questions**, with their message IDs, and the next check.
   - **Waits that die with this session.** Each background command or timer still running and what it waits for, or that there are none. Say when a job itself runs here, because closing the session kills it.
   - **This session.** The harness and session ID when `role.py status` prints one (add `--agent <harness>` if it finds more than one), plus the Orca session ID and title of a chat or the terminal handle of a terminal agent.
3. Start the successor as the handoff's last step says. For a mission do not ask who takes over: use the agent Victor named, else your own. The prompt makes it the Coordinator of this mission, names the `coordination` skill, the record, the handoff file and this guide, says which language to use with Victor from the first message, and identifies this session as the one to retire.
4. Once the prompt is delivered, stop ordinary work so nothing is done twice, but stay available. If the successor fails before it confirms ownership, check what it did, take the work back and, under a protocol, register again. Once it confirms, run `role.py clear` and only forward what arrives. When the jobs and replies it named have settled, report that with `orca orchestration send --type handoff` as your last act.

**The owner of a part** hands off through its [report](../../coordination/coordinator.md#when-you-own-a-part), because only the Coordinator who talks with Victor opens the next one. It opens nothing new, lets its Workers settle and does steps 1 and 2, with its brief as the record. Its `worker_done` says that the part is unfinished and names the handoff file, which goes to a new Coordinator with the same brief and this guide.

## Taking over

Whoever takes over a part does steps 2 and 3, because the old owner has settled.

1. Speak to Victor in the recorded language from your first message.
2. [Set the role](../../coordination/coordinator.md#start) with the same mission file, and your own dispatch for a part. The owner of the mission also binds the recorded Run, if any, with `orca orchestration run-use --id <run>` and, under a protocol, [registers](../../coordination/orca.md#crew-assistant), naming the previous registration and its open questions. Then [check the live state](../../coordination/orca.md#resume) against the files.
3. Move what is tied to the old session. For each recorded wait, read the result if it finished, or start your own wait on the same job. Never start the job twice. Two things cannot move: a job that runs inside that session, and a reply still to come to its Orca ID or handle, unless you verify its transfer to you.
4. Check that the recorded Orca ID or handle is still the old owner. If it is idle and nothing is left there, retire it now without a message, because a message wakes it. Otherwise confirm ownership with `orca orchestration send --type handoff`, name what is left and ask it to report when that settles. Its report wakes you, and then you retire it.

To retire it, run `role.py clear --session <harness> <id>` if a harness session ID was recorded. Then:

- **Terminal:** `orca terminal close --terminal <handle> --tab --json`. Drop `--tab` when the tab holds other panes.
- **Chat:** Orca's CLI cannot close one. Mark it with `orca chat rename --session <id> --name "Handed off: <title>"`, confirm ownership to it if you have not, and ask Victor once to close that tab. Never report it as closed.
