---
name: claude-docs
description: Reads, inspects, adds tabs to or edits a Claude Doc (a claude.ai/artifact/... link, a Claude Doc UUID, a shared tracker such as a team's experiment tracker) from an agent that is not Claude, by delegating to a Claude Sonnet worker in Orca. Use when Antigravity, Codex or another non-Claude agent is asked to read or update a Claude Doc, because the Claude Docs connector lives on Claude Code's claude.ai account and not on those agents. Claude Code uses the connector directly.
---

# Claude Docs

The Claude Docs connector (tools `mcp__claude_ai_Claude_Docs__*`) is available only to Claude sessions. Never web-fetch a `claude.ai/.../artifact/...` link: only the docs tools read a doc. The link ends in a 22-character id or a UUID, and a link can be another kind of artifact. Give the first `read` the whole link as the id (the guide accepts the link or its trailing id) and take every later id, such as the project, tab and body ids, from what that read returns instead of from the link.

- **Running as Claude Code:** call the connector yourself. Load its `guide` (`topic.index`, then `topic.editing` or `topic.tabs` as the task needs) before the first call, and follow steps 2 and 4 below. Start no worker.
- **Running as anything else:** delegate to one Claude Sonnet worker and keep that worker for the whole job, as below. Load the `orchestration` skill first if you have not (`orca skills get orchestration`), and use the executable it names.

## Steps for a non-Claude agent

1. **Read first, read-only.** Resolve the latest Sonnet ID with `"<skill-base-dir>/../coordination/scripts/model.py" claude sonnet --id`, where `<skill-base-dir>` is the folder of this file. Write the spec to a file with your file tool (no heredocs), then start the worker:

   ```text
   ORCA orchestration worker-start --environment local --worktree current --agent claude --model <sonnet ID> --spec-file <spec.md>
   ```

   The spec says: the doc link or id; that this pass is read-only and the worker edits nothing; to load the Claude Docs connector guide before its first call; to read every tab the task touches and write a snapshot to a scratch file outside the repository, then name that path in `worker_done`. The snapshot holds, per tab: tab id and name, body id, current revision, the block ids (with each table's row and cell ids), dropdown enum ids with their indices, the owner or author of each row or section when the doc shows it, and the existing text. End your turn; Orca wakes you with `worker_done`. Do not poll.

2. **Review the snapshot before any write.** Read the file. Check who owns each row or section and the current revision. Never overwrite another person's text or edit a row another person owns; add your own row or tab instead. Confirm shared or outward-facing edits with the user when they are not already approved.

3. **Apply the edits through the same worker.** Its context already holds the doc and the ids, so send the instructions to it instead of starting a new one:

   ```text
   ORCA orchestration send --to dispatch:<dispatch_id> --subject "<edit>" --body-file <edits.md> --json
   ```

   The body lists each change exactly: target tab or block id, the old text it expects, the new text. It tells the worker to re-read each block right before changing it so a stale revision never gets overwritten, to leave anything that changed since the snapshot alone and report it, to re-read after editing and check nothing was truncated or garbled, and to return in `worker_done` the new tab and row ids, the new revisions and anything it skipped. End your turn.

4. **Check the report.** Compare the returned ids and revisions with what you asked for. Say to the user what changed, what the worker skipped and why, and the doc link. If the worker was closed, `send` reopens it.

Do not hardcode a doc id in a skill, note or script. The user's message names the doc each time.
