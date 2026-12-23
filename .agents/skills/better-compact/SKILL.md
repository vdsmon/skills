---
name: better-compact
disable-model-invocation: true
description: A better /compact. Audits in-flight session state and saves what compaction would lose (local commits, state files, notes); on Claude Code it then hands over a focus message for /compact and a follow-up that resumes the work.
argument-hint: "[--message-only | --propose]"
allowed-tools:
  - Bash(git status *)
  - Bash(git log *)
  - Bash(git diff *)
  - Bash(git add *)
  - Bash(git commit *)
  - Bash(git stash push *)
  - Bash(bash *handoff/scripts/baseline.sh*)
---

# Better-Compact

Compaction drops the conversation history and keeps only a summary. Anything not saved outside the chat (a half-written plan, an unsaved snippet, a background task name) is gone. This skill audits the session and saves what would be lost. On Claude Code it then hands over a message that steers the summary and a follow-up that resumes the work, for the user to send with `/compact`. Codex and Antigravity compact on their own when their context is full, and take no `/compact` from Orca Chat, so there it stops after the saves.

On Codex and Antigravity no message steers the summary: where this text says the compact message, read the report. What must survive is saved to disk in step 2; what finds no home there is named in the report, the last thing their summary reads.

Below, `<skill-base-dir>` is this skill's base directory, the folder holding this file.

## When to use

Use it when the user wants to compact, or asks whether they should, or wants what compaction would lose saved before it comes. This skill acts (commits, writes files), so it runs only when the user asks. To save state and stop without compacting, the user runs the handoff skill instead.

## Modes

Raw input: `$ARGUMENTS`

- `$ARGUMENTS` contains `--message-only` (or `-m`, `message only`, `just the message`, `skip audit`) -> **message-only mode** (Claude Code only; elsewhere there is no message, so run full mode): skip steps 1-2, jump straight to step 3. Still run the baseline command from step 1 (or `git status --short` and `git log -5 --oneline` if refused) so the message can cite branch + recent commits accurately, but no audit summary, no saves.
- `$ARGUMENTS` contains `--propose` (or `-p`, `propose only`, `don't act`, `just list`) -> **propose mode**: step 2 lists the save-actions under **Action needed** instead of doing them, then the message. Do nothing until the user answers; on a go-ahead, run the approved saves, re-run the baseline, hand over again.
- Otherwise -> **full mode**: all three steps in order (steps 1 and 2 on Codex and Antigravity), saves carried out.

Also honour natural language overrides mid-conversation: "skip audit, just give me the message" -> message-only without re-running; "don't do anything, just list it" before the saves ran -> propose.

## The three steps

Do them in order. In full mode never skip step 1: its point is to catch what would be lost.

### 1. Assess: what's in flight?

Read `<skill-base-dir>/../handoff/references/audit.md` and follow **Assess** with `bash "<skill-base-dir>/../handoff/scripts/baseline.sh"` as the baseline command.

Compaction keeps running tasks, schedules and the task list. Point the compact message to ignored plan or state files from the baseline.

**Conversation-only knowledge**
- Verbal decisions not in any file: chosen approach, user preference, debug breakthrough. Always goes in compact message (step 3). Use step 2 to decide where to save it.

### 2. Save: do what needs saving

Follow **Save and tidy** in the audit reference. In propose mode, list the actions under **Action needed**. In full mode, save now.

- **Write a note or diary entry** for chat-only decisions, in the file the project already keeps for them. Don't invent a new doc.
- **Capture background output:** read a finished task, summarize it into the note or the compact message before the buffer is useless.
- **Save a memory** only for preferences or standing instructions the user gave about how you should work, if your system prompt names a memory directory.
- **Record a company's facts** (people, owners, projects, IDs, run status) in that company's knowledge base only when the user's settings or instructions already let you write there without asking. Otherwise keep them in the existing project note or, if there is none, in the compact message or report.

Name still-needed tasks and schedules by ID in the compact message so the next turn recognizes their notifications. Put the open thread in the compact message and the next move in the follow-up.

Ask once: one question batching every held-back item, recommended choice first for each. Do everything else in the meantime; the saves never wait on the answer. On a yes, act, re-run the baseline, hand over again (step 3).

After the saves, re-run the baseline script so the compact message cites the state after them: new commit hashes, updated paths.

**Nothing needs saving -> emit nothing here. Go straight to the compact message.** No "state is clean" line, no recap (that's noise).

### 3. Compact (Claude Code only): message, follow-up, hand-over

On Codex and Antigravity, stop after step 2: print the report (see Format) and end the turn.

The summarizer that `/compact` runs reads the whole conversation; the message only steers it. The follow-up is sent verbatim as the first prompt after compaction. Split them with no overlap:

- **Compact message**, 1-3 sentences: what the summary must keep and what it can drop. Keep the live thread, decisions with their why, exact paths and hashes of what step 2 saved (local, unpushed), every held-back item still awaiting a yes, what not to redo. Drop finished side threads and settled dead ends. Don't retell what was done, and don't name the next step.
- **Follow-up**, one imperative sentence: the first action on resume, naming the file or command to touch first. No context; the summary carries it.

Hand over:

- Print the two blocks below and ask the user to send the compact block, then the follow-up at once, so it queues behind the compaction and fires when it finishes. You cannot compact yourself: `/compact` works only when the user sends it.
- When a question is held back, propose mode waits for a go-ahead, or you advise against compacting (see Notes), say so above the blocks: the user sends them once that is settled.
- After a yes to a held-back item: act, re-run the baseline, hand over again.

## Format

No audit recap, no step narration. Saves or tidying done -> lead with **Saved before compacting**, one line per action with its evidence (commit hash and subject, file path, what the note holds, what was stopped and why it was stale). Something held back -> **Needs your yes** with the single batched question. Neither when nothing needed saving (the common case). Then, on Claude Code, the blocks; on Codex and Antigravity, **Keep** for what step 2 found no home for on disk, then one line: "<agent> compacts on its own when its context is full."

```
**Saved before compacting**
- [action taken, with evidence]

**Needs your yes**
[one question covering every held-back item, recommended choice first]

**Compact message** — paste and send:
```text
/compact [the focus message]
```

**Follow-up** — queue this while compact runs; it fires when compact finishes:
```text
[the next action]
```
```

On Codex and Antigravity, the blocks give way to:

```
**Keep**
- [what the summary must keep that found no home on disk: a decision and its why, a held-back item, a running task's id]

<agent> compacts on its own when its context is full.
```

Propose mode: **Action needed** (one line per save-action, with rationale) in place of **Saved before compacting**, then the blocks. Message-only mode: no Saved or Needs-your-yes.

## Example

Saved `4e1a9c2` wip(limiter): jittered backoff, regression test pending; summarized the finished `bash_3` traces under Findings in `.flow/hotfix-503/plan.md`; synced that plan to "fix in progress".

- Message: `Keep the 503 hotfix on hotfix/rate-limit-503: root cause is a thundering herd on token refresh (Findings in .flow/hotfix-503/plan.md); the fix is local commit 4e1a9c2, not pushed. Drop the repro runs; the traces are enough.`
- Follow-up: `Add a regression test for the jittered backoff in src/limiter.ts, run the limiter suite, then commit.`

## Notes

- Compact message is *yours*, so don't parrot user in-session. They compact because they trust you preserve what matters.
- State genuinely chaotic (many unfinished threads, half-implementations): say so, recommend *against* compacting until sorted, even in message-only mode (on Codex and Antigravity, say what to sort before their own compaction comes). Save what's clearly real work anyway. Losing one session context cheap; losing track of in-flight work not.
