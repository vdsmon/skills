---
name: prune
disable-model-invocation: true
description: Sweeps a repository for what it no longer needs and deletes it, with every trace it left in tests, docs, config, notes and on the machine. Repeats until a pass finds nothing.
argument-hint: "[path, area or thing to prune; the whole repository by default]"
---

# Prune

Leave less to maintain. Old code earns no respect for being there: what a design built from scratch would not have goes, whole. The user invoking this skill authorizes deleting what you can prove is not needed. It does not authorize guessing.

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

## 2. Prove and remove

Follow [the removal guide](removal.md) for each candidate. Delete what is sure without asking. Hold what is leaning or theirs for the report.

A sweep also reaches past the repository, so:

- Change an app's settings through the app or its CLI, never its database. Compare the settings file before and after, and put back anything else the tool changed.
- When a guard or a permission rule refuses a command, respect what it protects. Never look for a wording that gets past it.
- Commit, push and install the way the repository's guide says.
- Deleting a remote branch, a cloud resource or anything shared needs a yes that names it.

## 3. Again

Each removal can orphan something else, so hunt again. Stop when a full pass finds nothing new that is sure. Do not promote a leaning item to sure in order to finish.

When the problem is the design and not dead weight, leave it and name it. [Trellis audit](../trellis-audit/SKILL.md) finds those and changes nothing.

## 4. Report

- **Broke or could not check:** first, when there is any.
- **Pruned:** each thing, the evidence in a few words, and how to restore it: the commit, the saved ref or bundle, or "in the Trash".
- **Your call:** the leaning items and theirs, with your recommendation, in one question.
- **Kept:** what looked dead and is not, and who uses it.
