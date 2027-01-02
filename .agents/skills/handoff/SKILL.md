---
name: handoff
disable-model-invocation: true
description: Audits in-flight session state, saves what only the conversation knows into files and memory, writes a handoff note and a resume prompt, then hands the work to a fresh Claude, Codex or Antigravity agent in this Orca workspace through Orca's handoff.
argument-hint: "[claude|codex|antigravity|none] [--note-only]"
allowed-tools:
  - Bash(git status *)
  - Bash(git log *)
  - Bash(git diff *)
  - Bash(git rev-parse *)
  - Bash(git stash push *)
  - Bash(git add *)
  - Bash(git commit *)
  - Bash(bash *handoff/scripts/baseline.sh*)
  - Bash(bash *handoff/scripts/handoff.sh*)
---

# Handoff

A fresh session (another agent, another machine, another day) starts only from disk and from persistent memory. Nothing of this conversation reaches it: no summary, no background task output, no session-only schedule, no task list. Even a resumed conversation never gets background output back, and the user may never resume. So save as if the next session starts fresh. This skill audits what the conversation still holds, saves it where the next session will look, writes one note, and hands the work to a fresh agent in this Orca workspace, often another agent because this one is out of usage.

When this session coordinates a mission, [Handing off a mission](references/mission.md) says what the change of owner adds to these steps.

`better-compact` is the sibling for compaction, where a summary survives and carries context. Here plan for nothing surviving, so every finding becomes a file or a memory entry, never a message.

Below, `<skill-base-dir>` is this skill's base directory, the folder holding this file.

## Modes

Raw input: `$ARGUMENTS`

- Names an agent (`claude`, `codex`, `antigravity`, or the same words in prose): step 4 hands the work to it. `none` (or "no agent", "I'll resume it myself"): step 4 launches nothing. No agent named: step 4 asks.
- Contains `--note-only` (or "just the note", "skip the audit"): skip steps 1 and 2. Follow step 3 with what you already know, then hand over.
- Otherwise: all four steps, in order.

Honour overrides mid-conversation ("skip the audit, just write the note").

## The four steps

### 1. Assess: what only this conversation knows

Read `<skill-base-dir>/references/audit.md` and follow **Assess** with `bash "<skill-base-dir>/scripts/baseline.sh"` as the baseline command.

Capture unread output from running jobs too, and note which are unfinished. A fresh session loses its task list and session-only schedules. Identify wanted reminders and crons that need recreating, allowing for any with their own re-arm hook.

**Conversation-only knowledge**
- Decisions and why (the approach chosen, the approach rejected and what failed), preferences the user stated, debug findings, numbers, deadlines. With compaction these ride in the summary. Here they go into the handoff (step 3).

### 2. Save: do what needs saving, then report

Follow **Save and tidy** in the audit reference now. Capture background results in the handoff and the state file they belong to. Put real open work, wanted session-only schedules, unanswered messages and every held-back item under **Pending**. Step 4 determines who asks for a yes.

### 3. Write the handoff and save any working preferences

Pick the state dir: the folder of the mission record or brief when this session coordinates; else the repository's own state directory when it has one (`.flow/`, `.sweep/`, a notes directory the project uses); else, inside a repository, `$(git rev-parse --absolute-git-dir)/handoff`, which survives a reboot and is never committed; outside one, use a durable task directory outside agent memory. Never the session scratch or temp directory: the next session cannot see it, and a reboot deletes it.

```bash
bash "<skill-base-dir>/scripts/handoff.sh" <state-dir>
```

It writes `<state-dir>/HANDOFF.md` with the git baseline embedded and the sections to fill, keeping an earlier handoff as `HANDOFF.prev.md`. Fill the sections by editing the file:

- **Where we are:** the task, the branch, the stage. One paragraph.
- **Done this session:** milestones, counts, commits.
- **Decisions and facts that live only here:** the conversation-only findings from the audit.
- **Pending:** held-back items awaiting a yes, background output captured and what it said, crons and reminders to recreate, chips still open, messages to answer.
- **Next step:** the first action of the next session, with the file or command to touch first; when Pending holds items awaiting a yes, asking the user about them comes first.
- **Resume prompt:** the first message of the next session. It names this file.

If your system prompt names a memory directory, use its format to save only preferences or standing instructions the user gave about how you should work. Keep project state in `HANDOFF.md`. Record a company's facts (people, owners, projects, IDs, run status) in that company's knowledge base only when the user's settings or instructions already let you write there without asking. Otherwise `HANDOFF.md` keeps them for the next session.

### 4. Hand over

Hand the work to a fresh agent in this same Orca workspace, where the branch, the stash and `HANDOFF.md` are, with Orca's full handoff: load the `orca-cli` skill for the Orca executable and the guide, then, from this workspace,

```bash
orca agent launch --agent <claude|codex|antigravity> --prompt "<resume prompt>" --json
```

`--worktree` defaults to the workspace holding the current directory. The handoff is done when the result's `launch.prompt.outcome` is `journaled` or `handed-to-terminal`; report `launch.outcome.handle` and do not wait for the new agent. If the reply is lost, follow the guide's `--retry-launch`; never launch a second agent.

- **Agent named:** launch now. Do not ask the held-back items here: they wait under Pending, and the new agent asks them first, so two sessions never act on the same work.
- **No agent named:** ask one question: who takes over (Claude, Codex, Antigravity, or none), plus every held-back item, recommended choice first for each. Then end the turn. On the answer, act on each yes, edit the handoff (move the item from Pending to Done this session; do not re-run `handoff.sh`, which starts a blank note), then launch. When the user said they will not be around ("just save everything", "I won't answer"), ask nothing and launch nothing; Pending still lists the items.
- **None, or no launch possible** (not inside an Orca workspace, `orca` missing, the launch refused): launch nothing and say why. The printed resume prompt resumes the work by hand.

Print the format below and nothing else. Do not start new work after this; the next thing that happens is the exit.

## Format

No audit recap and no step narration. Leave out **Saved before exit** when nothing needed saving, **Needs your yes** when there is no question, and **Handed to** when nothing was launched.

```
**Saved before exit**
- [action taken, with evidence: commit hash and subject, file path, what the note holds, what was stopped and why it was stale]

**Needs your yes** (also under Pending in the handoff)
[one question: who takes over, and every held-back item, recommended choice first]

Handoff: `<state-dir>/HANDOFF.md`. [If a preference was saved: Memory: `<file>`.]

**Handed to** <agent> in this workspace (`<handle>`), resume prompt delivered.

**Resume prompt**, also for pasting by hand:
```text
Resume from <state-dir>/HANDOFF.md: [one sentence on where we are]. First: [the next step].
```

The session can be closed. [For a mission: Keep this session open until the new one retires it.]
```

## Rationalizations to refuse

| Thought | Answer |
|---|---|
| "git status is clean, nothing to save" | Clean status says nothing about decisions, background results, crons, or messages. |
| "I'll put it in the commit message" | A commit message describes a change. The next session reads memory and the handoff first. |
| "The user will remember" | The user's memory is not the next session's. |
| "The new agent gets the resume prompt, so the note can be short" | The prompt names the note; the note is all the new agent knows. Another agent shares none of this one's memory. |
| "The cron will recreate itself" | A fresh session gets back only the crons with their own re-arm hook; a resume of this same conversation restores the unexpired rest, and the user may never resume. List every cron still wanted. |
| "The background job is still running, I'll leave it" | Its output dies with the session. Capture what it wrote and say it was unfinished. |
| "This is scratch, but committing it is safer" | Scratch in history is noise the next session must undo. Name it in the handoff instead. |
| "The handoff is enough, memory is redundant" | A working preference can apply long after this handoff. Save it in memory when available. |
| "No agent was named, I'll pick one" | The reason to hand off is often that one agent is out of usage, and only the user knows which. Ask. |
| "I will finish the pending fix while I am here" | This skill records state; it does not advance the work. A last-minute change lands unreviewed, and the handoff then says the wrong thing about where the work stands. |
| "The throwaway directory is gitignored, so I will delete it" | Deleting is destructive and nobody asked. Name it in the handoff as safe to delete. |
| "One memory file per loose end keeps things tidy" | List loose ends under Pending. The resume prompt points to the handoff. |
| "The benchmark is dead, the chip is moot, I will close them" | Only a checkable fact closes an item: the run finished, the PR merged. Judgments about pending items belong to the next session. Record what you saw (the log stopped at size 2 of 3; the README has no badge) and leave the items open. |
| "I will answer the other session's question myself" | Record it as unanswered with the current status. The person answers. |
| "The next step is really something else, I will re-scope it" | Write the next step as agreed. Put the observation under decisions and facts; the next session decides. |
