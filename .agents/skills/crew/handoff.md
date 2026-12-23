# Handoff between Architects

The successor knows only the checkpoint and its first prompt. Whatever they leave out is lost, and one Architect at a time owns the line of work.

## Handing off

1. Stop at a clean point. Bring the notebook or plan up to date, or write a brief checkpoint when there is none, so it stands alone: original direction, limits, the Run ID or that there is none, open workers and gates with their IDs, pending questions with their message IDs, and the next check.
2. Record what only this chat shows:
   - **The language Victor speaks here.** The checkpoint and the prompt stay in English, so the successor cannot infer it.
   - **Waits that die with this session.** Each background command or timer still running and what it waits for, or that there are none. Say when the job itself runs in this session, because closing the session kills it.
   - **This session.** The harness and session ID when `crew role status` prints one (add `--agent <harness>` if it finds more than one harness), plus the Orca session ID and title of a chat or the terminal handle of a terminal agent (`orca agent list --worktree current --json`, `orca terminal list --worktree current --json`).
3. Start the successor in this workspace with `orca agent launch --agent <id> --prompt "<prompt>" --json`. The prompt appoints it Architect, names the `crew` skill, the checkpoint and this guide, says which language to use with Victor from the first message, and identifies this session as the one to retire.
4. Once the launch reports the prompt delivered, pause ordinary work so nothing is done twice, but stay available. If the successor fails before it confirms ownership, check what it already did and take the work back. It may retire this session without a message when nothing is left here. If it confirms ownership instead, stop acting and forward anything that arrives. When the jobs and replies it names have settled, report that to it with `orca orchestration send --type handoff` as your last act.

## Taking over

1. Speak to Victor in the recorded language from your first message, whatever language the prompt and files use.
2. Take ownership. If the checkpoint names a Run, bind it with `orca orchestration run-use --id <run>`. Check the live workers and pending questions against the checkpoint, and update the [registration](autonomous.md#register-once) if there is one.
3. Move what is tied to the old session. For each recorded wait, read the result if it finished, or start your own wait on the same job. Never start the job twice. Two things cannot move: a job that runs inside that session, and a reply still to come to its Orca ID or handle, unless you verify its transfer to you.
4. Check that the recorded Orca ID or handle is still the old Architect, then:
   - **Nothing is left there and it is idle:** retire it now. Do not message it first, because that wakes it.
   - **Something is left, or it is still working:** confirm ownership with `orca orchestration send --type handoff`, name what is left and ask it to report when that settles. Carry on with your own work and never poll. Its report wakes you and replaces the idle check, so retire it then.

To retire it, run `crew role clear --session <harness> <id>` if a harness session ID was recorded. Without one there is no role marker to clear. Then:

- **Terminal:** `orca terminal close --terminal <handle> --tab --json`. Drop `--tab` when the tab holds other panes.
- **Chat:** Orca's CLI cannot close a chat, and `terminal close` refuses one. Mark it with `orca chat rename --session <id> --name "Handed off: <title>"`, confirm ownership to it if you have not, and ask Victor once to close that tab. Never report it as closed.
