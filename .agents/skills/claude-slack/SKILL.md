---
name: claude-slack
description: Reads a Slack link or permalink (https://<workspace>.slack.com/archives/<channel>/p<digits>), searches Slack, inspects a thread, or posts or replies in Slack from an agent that is not Claude, by delegating to a Claude Sonnet worker in Orca. Use when Antigravity, Codex or another non-Claude agent needs Slack content or must send something there, because the Slack connector lives on Claude Code's claude.ai account and not on those agents. Claude Code uses the connector directly.
---

# Claude Slack

The Slack connector (tools `mcp__claude_ai_Slack__*`, for example `slack_read_thread`, `slack_read_channel`, `slack_search_public_and_private`, `slack_send_message`) is available only to Claude sessions. Some of its tools are deferred: load them with ToolSearch before the first call.

- **Running as Claude Code:** call the connector yourself, with the permalink parsing and the send gate below. Start no worker.
- **Running as anything else:** delegate to one Claude Sonnet worker and keep that worker for the whole job. Load the `orchestration` skill first if you have not (`orca skills get orchestration`), and use the executable it names.

## Parse a permalink before briefing

`https://<workspace>.slack.com/archives/<CHANNEL_ID>/p<16 digits>` gives `channel_id = <CHANNEL_ID>` and the message `ts` by putting a `.` six digits from the end: `.../archives/C0123456789/p1700000000123456` is channel `C0123456789`, `ts = 1700000000.123456`.

With `?thread_ts=<TS>&cid=<CHANNEL_ID>` the link points at a reply: `thread_ts` is the thread parent. Give the worker both `thread_ts` and the reply `ts`, so it reads the whole thread from the parent and marks the linked reply.

## Steps for a non-Claude agent

1. **Read, read-only.** Resolve the latest Sonnet ID with `"<skill-base-dir>/../coordination/scripts/model.py" claude sonnet --id`, where `<skill-base-dir>` is the folder of this file. Write the spec to a file with your file tool (no heredocs), then start the worker:

   ```text
   ORCA orchestration worker-start --environment local --worktree current --agent claude --model <sonnet ID> --spec-file <spec.md>
   ```

   The spec gives the parsed `channel_id`, `ts` and `thread_ts` (or the search or channel to read), says that this pass sends and reacts to nothing, and asks the worker to read the target message plus the thread or surrounding channel context, resolve user ids to names where it can, save a long thread to a scratch file outside the repository, and return a short structured summary in `worker_done` (who said what, decisions, open questions, the linked message) with the scratch path when there is one. End your turn; Orca wakes you with `worker_done`. Do not poll.

2. **Gate every outward action.** Never send a message, thread reply, DM, scheduled message or reaction without the user's explicit approval of the exact target (channel and thread) and the exact text. Never put secrets, keys or credentials in Slack. Show the draft and target to the user, and end your turn until they approve.

3. **Send through the same worker.** After the approval, reuse the worker that read the thread:

   ```text
   ORCA orchestration send --to dispatch:<dispatch_id> --subject "<post>" --body-file <message.md> --json
   ```

   The body names the channel id, the `thread_ts` when it is a reply, and the approved text verbatim, and tells the worker to send exactly that and nothing else, then return the sent message `ts` and permalink in `worker_done`. End your turn. If the worker was closed, `send` reopens it.

4. **Report** what was read or sent, with the permalink, and anything the worker could not reach (a private channel the connector cannot see, for example).
