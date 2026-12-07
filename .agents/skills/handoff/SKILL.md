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

`better-compact` is the sibling for compaction, where a summary survives and carries context. Here plan for nothing surviving, so every finding becomes a file or a memory entry, never a message.

Below, `<skill-base-dir>` is this skill's base directory, the folder holding this file.

## Modes

Raw input: `$ARGUMENTS`

- Names an agent (`claude`, `codex`, `antigravity`, or the same words in prose): step 4 hands the work to it. `none` (or "no agent", "I'll resume it myself"): step 4 launches nothing. No agent named: step 4 asks.
- Contains `--note-only` (or "just the note", "skip the audit"): skip steps 1 and 2. Write the handoff and the memory entry from what you already know, then hand over.
- Otherwise: all four steps, in order.

Honour overrides mid-conversation ("skip the audit, just write the note").

## The four steps

### 1. Assess: what only this conversation knows

Gather the mechanical baseline in one call:

```bash
bash "<skill-base-dir>/scripts/baseline.sh"
```

It prints the branch and upstream, `git status --short` with counts, the last five commits, the stash count, and the gitignored plan or state files modified after the last commit. If the script is refused, fall back to `git status --short` and `git log -5 --oneline`.

Audit silently; do not dump a recap. The audit feeds step 2. Check:

**Code state**
- Uncommitted changes: which are real work and which are scratch (debug dumps, throwaway files)? Real work must land in a commit or a stash. Scratch stays out of git. Think carefully here: a wrong call on this line loses actual work or pollutes history.
- Repo rules and standing user instructions about commits and branches (CLAUDE.md, AGENTS.md, what the user said this session): they bound step 2.

**Workflow state**
- Plan and state files the session read or wrote: do they say where the work stands now? The script's "ignored files changed after the last commit" list is the starting point. A plan file that still says "in progress" for a finished step misleads the next session.
- A skill or agent mid-invocation: is the next step derivable from disk?
- The task list or pending chips: session-local, a fresh session never sees them. Sort each: done but still open, no longer wanted, or real open work.

**Background work**
- Background tasks running or finished with unread output: read the output now. The buffer dies with the session, and a finished job nobody read is a result lost.
- A task still running: capture what it wrote so far and say it was unfinished.
- Crons, wake-ups, reminders scheduled inside this session: a fresh session does not get them back. List the ones still wanted so the next session recreates them. Only the ones with their own re-arm hook come back on their own.
- Messages from other sessions not yet answered: list them with what was asked.

List what still runs or is scheduled (your agent's task list, schedules and background tasks, such as Claude Code's `TaskList` and `CronList`) and sort each item: still needed, or stale. Stale means a checkable fact says its purpose is done: the CI it polls finished, the PR it watches merged, the server it ran was for a check that passed, the reminder's time is past. "Probably not needed" is not stale. A resume brings unexpired crons back, so a stale one would fire into it.

**Conversation-only knowledge**
- Decisions and why (the approach chosen, the approach rejected and what failed), preferences the user stated, debug findings, numbers, deadlines. With compaction these ride in the summary. Here they go into the handoff and into memory, or they are gone.

### 2. Save: do what needs saving, then report

Do it now, in blast-radius order (real work first). Don't propose and wait: the user may close the laptop right after sending the command. Act, then report.

Save-actions are persistence only:
- **Commit real work** locally, or **stash** it (`git stash push -m "<what state it's in>"`) when a commit doesn't fit. Scratch stays out.
- **Sync plan and state files** to where the work stands.
- **Capture background output** into the handoff (and into the state file it belongs to).
- **List session-only crons, reminders, chips, and unanswered messages** still wanted, for the handoff.

Tidy what step 1 found stale, without asking, after saving what each item was for:
- **Stop** a stale monitor, watch, cron, wake-up or loop, and a background process this session started whose job is done.
- **Fix the task list:** mark finished items done, delete the ones no longer wanted; the real open work goes under **Pending**.

Commits:
- Follow the repo's conventions: message style, attribution rules, branch. Message says what state the change is in (WIP, tests pending).
- Stage by path. Never `git add -A` / `git add .`: sweeps in scratch and secrets.
- New commit only (no amend, no history rewrite), local only: never push.
- Hook rejects the commit: don't bypass (`--no-verify`). Hold it back, say why.

**Ask first.** Hold these back, never act unasked:
- hard to reverse or outward-facing: push, force-push, merge, PR creation, sending messages, deleting or discarding changes (`git checkout --`, `git reset`, `git clean`, removing files);
- anything a repo rule or standing user instruction forbids ("push nothing new", "never commit to main");
- a commit that would include secrets, `.env`-like files or large generated artifacts (commit the rest; hold back those files);
- uncommitted changes where real work vs. scratch is unclear;
- paid, long-running or background jobs;
- stopping something still doing work (a build, a test run, a long or paid job).

Every held-back item goes into the handoff under **Pending** as awaiting a yes, so the question survives an exit with no reply. Step 4 says who asks it.

This skill saves state; it does not advance the work. A pending fix, a next step, a question from another session: record where it stands, do not do it now. Work done in the last minute lands unreviewed and the handoff then misreports where things are. Likewise, do not judge pending items closed on a hunch (a benchmark "dead", a chip "moot"): record what you observed and leave the call to the next session. Only a checkable fact closes one (the stale test in step 1).

### 3. Write the handoff and the memory entry

Pick the state dir: the repository's own state directory when it has one (`.flow/`, `.sweep/`, a notes directory the project uses); else, inside a repository, `$(git rev-parse --absolute-git-dir)/handoff`, which survives a reboot and is never committed; outside one, next to the memory files. Never the session scratch or temp directory: the next session cannot see it, and a reboot deletes it.

```bash
bash "<skill-base-dir>/scripts/handoff.sh" <state-dir>
```

It writes `<state-dir>/HANDOFF.md` with the git baseline embedded and the sections to fill, keeping an earlier handoff as `HANDOFF.prev.md`. Fill the sections by editing the file:

- **Where we are:** the task, the branch, the stage. One paragraph.
- **Done this session:** milestones, counts, commits.
- **Decisions and facts that live only here:** every item from the last audit bullet.
- **Pending:** held-back items awaiting a yes, background output captured and what it said, crons and reminders to recreate, chips still open, messages to answer.
- **Next step:** the first action of the next session, with the file or command to touch first; when Pending holds items awaiting a yes, asking the user about them comes first.
- **Resume prompt:** the first message of the next session. It names this file.

Then the memory entry, in the memory directory named in your system prompt: one file per fact with its frontmatter, plus one pointer line in `MEMORY.md`, which the next session loads automatically. Write a `project` entry: the state of the work as of today's date, where `HANDOFF.md` is (absolute path), the next step, the gotchas. A preference the user stated is a separate `user` or `feedback` entry, because it outlives this piece of work. Keep the project entry short: the handoff holds the detail; memory holds the pointer plus what must survive even if the handoff is never opened. When the system prompt names no memory directory, the handoff is the memory: say so, and print its path.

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

Handoff: `<state-dir>/HANDOFF.md`. Memory: `<file>`.

**Handed to** <agent> in this workspace (`<handle>`), resume prompt delivered.

**Resume prompt**, also for pasting by hand:
```text
Resume from <state-dir>/HANDOFF.md: [one sentence on where we are]. First: [the next step].
```

The session can be closed.
```

## Rationalizations to refuse

| Thought | Answer |
|---|---|
| "git status is clean, nothing to save" | Clean status says nothing about decisions, background results, crons, or messages. The last audit bullet is the one that bites. |
| "I'll put it in the commit message" | A commit message describes a change. The next session reads memory and the handoff first. |
| "The user will remember" | The user's memory is not the next session's. |
| "The new agent gets the resume prompt, so the note can be short" | The prompt names the note; the note is all the new agent knows. Another agent shares none of this one's memory. |
| "The cron will recreate itself" | A fresh session gets back only the crons with their own re-arm hook; a resume of this same conversation restores the unexpired rest, and the user may never resume. List every cron still wanted. |
| "The background job is still running, I'll leave it" | Its output dies with the session. Capture what it wrote and say it was unfinished. |
| "This is scratch, but committing it is safer" | Scratch in history is noise the next session must undo. Name it in the handoff instead. |
| "The handoff is enough, memory is redundant" | Nothing opens the handoff unless memory or a prompt points at it. |
| "No agent was named, I'll pick one" | The reason to hand off is often that one agent is out of usage, and only the user knows which. Ask. |
| "I will finish the pending fix while I am here" | This skill records state; it does not advance the work. A last-minute change lands unreviewed, and the handoff then says the wrong thing about where the work stands. |
| "The throwaway directory is gitignored, so I will delete it" | Deleting is destructive and nobody asked. Name it in the handoff as safe to delete. |
| "One memory file per loose end keeps things tidy" | Memory holds one pointer and what must survive on its own; the handoff holds the detail. Several files per session bloat the index the next session loads. |
| "The benchmark is dead, the chip is moot, I will close them" | Only a checkable fact closes an item: the run finished, the PR merged. Judgments about pending items belong to the next session. Record what you saw (the log stopped at size 2 of 3; the README has no badge) and leave the items open. |
| "I will answer the other session's question myself" | Record it as unanswered with the current status. The person answers. |
| "The next step is really something else, I will re-scope it" | Write the next step as agreed. Put the observation under decisions and facts; the next session decides. |

## Notes

- The saves run without asking. What needs a yes is asked once, batched, never twice, and by the new agent when one was named.
- The resume prompt is the next session's first message, so it must stand alone: the handoff path, one sentence of state, the first action.
