---
name: close
disable-model-invocation: true
description: Closes a session for good, with no next session to pick it up. Audits what only the conversation knows, saves each finding where it lives for good, and tidies what the session left running.
allowed-tools:
  - Bash(git status *)
  - Bash(git log *)
  - Bash(git diff *)
  - Bash(git rev-parse *)
  - Bash(git stash push *)
  - Bash(git add *)
  - Bash(git commit *)
  - Bash(bash *handoff/scripts/baseline.sh*)
  - Bash(bash *close/scripts/tidy-worktree.sh*)
---

# Close

No next session will pick this work up. Save what only this conversation knows where it lives for good, tie up what the session left running, and report.

Below, `<skill-base-dir>` is this skill's base directory, the folder holding this file.

## 1. Audit and save

Read `<skill-base-dir>/../handoff/references/audit.md`. Follow **Assess** with `bash "<skill-base-dir>/../handoff/scripts/baseline.sh"` as the baseline command, then **Save and tidy**. Use step 2 for the findings and **Needs your yes** for held-back actions.

## 2. Record and tie up

No handoff note and no pointer to one. Put each finding where it lives for good: the project's own notes, docs or issue tracker when it has one, else memory; update the existing `project` memory entry to today's state. A held-back item with no yes still gets a durable home there.

Then tie up without asking:
- for each linked worktree this session worked in or a handoff passed to it, and each Orca child worktree of the session's workspace (`orca worktree list --json`, `parentWorktreeId`), once its work is saved, run `bash "<skill-base-dir>/scripts/tidy-worktree.sh" <worktree> <base>`. Once the tree is clean and `git merge-base --is-ancestor <branch> <base>` confirms the merge, it removes the worktree and its local branch, an Orca workspace through `orca worktree rm`; it leaves the workspace hosting this session to Orca's cleanup, and leaves the worktree, saying why, when it cannot ask Orca. Report its line;
- cancel the watches, crons and wake-ups this session armed, after saving what they were for;
- read finished background output and save what it says. Stopping a job still running is ask-first; save what it wrote so far.

## 3. Report

Print the format below as your last message, and do nothing after it. The session ends when the user closes its terminal or chat.

If the user answers the held-back question, act on each yes, update where the item was recorded, and reprint only what changed.

## Format

No audit recap and no step narration. Leave out a section with nothing in it.

```
**Saved**
- [action taken, with evidence: commit hash and subject, file path]

**Tied up**
- [what was cleaned up, and why each was stale; a worktree left to Orca's cleanup, or left and why]

**Still open**
- [item: where it is now recorded]

**Needs your yes**
[one question covering every held-back item, recommended choice first]

[one line: "The session can be closed.", or "Keep it open: <reason>." while **Needs your yes** holds a question or a job still runs, since closing ends both]
```

## Rationalizations to refuse

| Thought | Answer |
|---|---|
| "No next session, so nothing to save" | Memory and the project's notes outlive this session. Run the audit anyway. |
| "The branch is merged, I'll remove the worktree myself" | Orca owns its workspaces: a merged child goes through `orca worktree rm`, and the one hosting this session waits for Orca's cleanup. Use the script, which asks Orca first. |
