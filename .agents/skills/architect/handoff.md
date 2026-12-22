# Handoff between Architects

The successor knows only the checkpoint and its first prompt. Whatever they leave out is lost, and one Architect at a time owns the line of work.

## Handing off

1. Stop at a clean point. Bring the notebook or plan up to date, or write a brief checkpoint when there is none, so it stands alone: original direction, limits, open workers and gates with their IDs, pending questions with their message IDs, and the next check.
2. Record what only this chat shows:
   - **The language Victor speaks here.** The checkpoint and the prompt stay in English, so the successor cannot infer it.
   - **This session.** The harness and session ID that `crew role status` prints, plus the Orca session ID and title of a chat or the terminal handle of a terminal agent (`orca agent list --worktree current --json`, `orca terminal list --worktree current --json`).
3. Start the successor in this workspace with `orca agent launch --agent <id> --prompt "<prompt>" --json`. The prompt appoints it Architect, names the checkpoint and this guide, says which language to use with Victor from the first message, and identifies this session as the one to retire.
4. Once the launch reports the prompt delivered, stop acting. Leave this session open for the successor to retire, and send it anything that still arrives here.

## Taking over

1. Speak to Victor in the recorded language from your first message, whatever language the prompt and files use.
2. Take ownership: bind the Run with `orca orchestration run-use --id <run>`, check the live workers and pending questions against the checkpoint, and update the [registration](workers/autonomous.md#register-once) if there is one.
3. Then retire the old session. Confirm that the recorded ID or handle is still the old Architect and that it is idle, and run `crew role clear --session <harness> <id>`.
   - **Terminal:** `orca terminal close --terminal <handle> --tab --json`. Drop `--tab` when the tab holds other panes.
   - **Chat:** Orca's CLI cannot close a chat, and `terminal close` refuses one. Mark it with `orca chat rename --session <id> --name "Handed off: <title>"` and ask Victor once to close that tab. Never report it as closed.
