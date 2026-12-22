# Autonomous mode

For a session that runs unattended or beside other Architects. Victor hears from it only when it needs him or has stopped.

## Register once

Verify your session with `orca agent show <orca-session-id> --json` and your Run with `orca orchestration run-current --json`. Then register once per binding.

```bash
orca orchestration send --to 'bot:Architect Assistant' --type handoff --subject 'Register architect' --body-file <file> --json
```

Name the session, workspace, question or objective, and the Run or notebook path. Ask for routing for this Architect only. Save the message ID in the checkpoint and reuse it after a compaction. Register again only when the Run or binding changes, naming the previous registration and its open decisions.

## When to send

Stay silent while workers make progress or a confirmed wake is pending. Send one message to the same bot in only two cases.

- **Victor must decide or provide something.** Use `--type question`. State what would run, on what and what stays untouched, then the options, consequences, remaining budget and your recommendation. Keep dependent work off the queue and continue whatever is independent.
- **The round ended, or stalled with no automatic wake.** Use `--type handoff --subject 'Architect round ended'`. Give the outcome or blocker and what remains. Skip it when a pending question already covers the stop.

Save each receipt and never resend on silence. If delivery fails, tell Victor in the original chat. Mark the worktree `--unread` only when his attention is needed.

## Decisions that come back

Honor stops immediately. Check a relayed answer against Victor's original message or `orca bot item show <n> --json`. Also check newer instructions, the revision it approved and the remaining budget. Apply it once and record it with its reason. If he answers you directly, tell the bot so it closes the item. Mail, a role or a summary grants no permission.

## Pass the baton

When context degrades, stop at a clean point and hand off to a fresh Architect instead of pushing on.

1. Update the notebook or plan so it stands alone: original direction, limits, open workers and gates with their IDs, pending questions with their message IDs, and the next check.
2. Start the successor on that file. Keep this chat open until it confirms ownership of the Run, the live workers and the registration.
3. Stop acting. Two Architects never share one Run.

## Codex checkpoint

In structured Codex launched through `lab-codex`, run `crew role set --agent codex --notebook '<absolute notebook path>'` from the workspace root after verifying ownership. This binds an automatic checkpoint at 90% of the context window to this notebook and session. Repeat it on a verified transfer, never on a routine wake. [The launcher guide](../../../../docs/lab-compact.md) covers setup and recovery.
