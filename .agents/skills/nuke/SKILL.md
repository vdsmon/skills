---
name: nuke
disable-model-invocation: true
description: Finds what a repository no longer needs and deletes it, with every trace it left in tests, docs, config, notes and on the machine. Repeats until a pass finds nothing.
argument-hint: "[path, area or thing to nuke; the whole repository by default]"
---

# Nuke

Cut the target to the bone. Old code earns no respect for being there: what a design built from scratch would not have goes, whole. Invoking this skill authorizes deleting what you can prove is dead. It does not authorize guessing.

**Target:** $ARGUMENTS

With no target, take the current repository and what it installed or left on this machine. Other projects are out of scope. Say the scope in one line, then start.

## 1. Hunt

Read the repository's guide and recent history first. A recent rename, migration or retired feature is where leftovers live. Look for:

- code, flags, options and environment variables nothing calls or sets
- finished migrations, compatibility paths and names from before a rename
- tests that rerun other tests, or that only guard something gone, and their fixtures
- docs, specs and measurements about things that no longer exist
- whole features nobody uses, however well they are built
- merged or abandoned branches, stashes and worktrees, caches, empty folders
- what it left outside: links, hooks, settings, launchers, state folders, notes and agent memories

Measure use instead of guessing it: call sites, logs, session transcripts, modification dates, the live process list.

## 2. Prove it is dead

A search of the repository is not proof. Before anything goes, look for users outside it: the settings of the agents and apps on this machine, hooks, launch agents, scripts on the PATH, dotfile sources, notes, and prompts that other tools send. A live tool can depend on a file that nothing in the repository mentions.

"I found no use" is only as good as the search. Say what you searched, and check that the search itself works by finding something you know is there. If a result contradicts what you told the user, correct it plainly before going on.

Sort each candidate:

- **Sure.** You looked where a user of it would be, and there is none. Delete it without asking.
- **Leaning.** Probably dead, or alive and not worth its cost. Ask, with the evidence and what would be lost.
- **Theirs.** Personal records, unpushed work, anything whose value only the user knows, and anything other people use. Ask.

## 3. Delete the whole trail

- Take the thing with its tests, docs, links, config, memories and mentions. A half-removed feature is new stale stuff.
- Keep it recoverable. In Git, commit. Outside Git, read it first, then move it to the Trash (`trash` on macOS) instead of deleting it for good. With neither available, ask.
- When something live points at the target, repoint or clear that first, check it, then delete.
- Change an app's settings through the app or its CLI, never its database. Compare the settings file before and after, and put back anything else the tool changed.
- When a guard or a permission rule refuses a command, respect what it protects. Never look for a wording that gets past it.
- Run the tests that cover what you touched. Commit, push and install the way the repository's guide says.

Deleting a remote branch, a cloud resource or anything shared needs a yes that names it.

## 4. Again

Each removal can orphan something else, so hunt again. Stop when a full pass finds nothing new that is sure. Do not promote a leaning item to sure in order to finish.

When the problem is the design and not dead weight, leave it and name it. [Trellis audit](../trellis-audit/SKILL.md) finds those and changes nothing.

## 5. Report

- **Broke or could not check:** first, when there is any.
- **Nuked:** each thing, the evidence in a few words, and the commit or "in the Trash".
- **Your call:** the leaning items and theirs, with your recommendation, in one question.
- **Kept:** what looked dead and is not, and who uses it.
