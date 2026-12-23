# Removing what is no longer needed

Everything kept has to be read, tested and updated by whoever comes next. Remove what no longer earns that cost, and spend on the proof in proportion to what a wrong deletion would break. This guide says how to prove and remove. Your role or the request says what is yours to delete.

## Find the reason it is there

Read its history and its users. Two cases justify removal:

- **Dead.** Nothing uses it.
- **Unneeded.** It runs, but a design built from scratch would not have it, the record shows no real case behind it, and nothing relies on what it does.

Size, age, ugliness or a growing budget says where to look. None of them proves disuse or authorizes a deletion.

## Match the proof to the reach

- **Private to one file or module.** Its call sites, dynamic lookups and history, then the tests that cover it.
- **Reachable from outside the code.** This covers commands, flags, environment variables, config keys, file paths, skills, hooks and public APIs. Look where a user of it would be: other repositories that call it, agent and app settings, scripts on the PATH, launch agents, dotfile sources, notes and prompts that other tools send. A live tool can depend on a file that nothing in the repository mentions.
- **Holds data or state, or other people use it.** A search cannot settle this. Ask the owner.

Measure use where a record exists: logs, session transcripts, the live process list. An old modification date is only a lead.

"I found no use" is only as good as the search. Check that the search works by finding something you know is there, and say what you searched. If a result contradicts what you told the user, correct it plainly before going on.

## Sort it

- **Sure.** You looked where a user of it would be, and there is none, or its removal meets the unneeded test above.
- **Leaning.** Probably removable, or used and not worth its cost. Someone else decides, with the evidence and what would be lost.
- **Theirs.** Personal records, unpushed work, stashes, uncommitted changes, anything whose value only the owner knows, and anything other people use. The owner decides.

## Remove every trace

- Take the thing with its tests, fixtures, docs, links, config and mentions. A half-removed feature is new stale stuff. If part of the trail is outside what you may change, propose the whole removal instead of leaving half.
- Keep an old name working only for a caller you can name.
- Repoint or clear anything live that points at it first, check that, then delete.
- Have a restore path that works before you delete, as [below](#keep-a-way-back). Without one, leave the thing alone and say so.
- Run the tests that cover what you touched, and list the removal with its evidence in your report.

## Keep a way back

A yes to remove something is not a yes to lose it. Saving a copy does not replace the owner's decision either. What restores it depends on where its only copy is:

- **Tracked file.** A commit that stays reachable and holds its current content.
- **Uncommitted changes.** Leave them and their worktree in place, and never add `--force` to a Git command that refuses because of them. Ask the owner whether to commit or discard them. A yes to remove the worktree does not answer that.
- **Stash, or commits on no branch or tag that stays.** Committing the sweep saves neither, and Git eventually collects what no ref reaches. Give each stash or commit a ref: `git update-ref refs/pruned/<name> <sha> ""`. The empty last argument makes Git refuse a name that already holds a backup, so pick another. Restore a stash with `git stash apply --index refs/pruned/<name>`, anything else with `git branch <name> refs/pruned/<name>`.
- **Ignored or other untracked file.** `git worktree remove` deletes ignored files without a warning. Read it, then move it to the Trash (`trash` on macOS).
- **The repository itself.** Add the refs above, since a bundle leaves out older stashes without them. Then run `git bundle create <file outside it> --all`, and treat its untracked files as above.

Restore it once in a scratch copy and compare before you delete the original. For a tracked file, reading it back from the commit is enough. Put the restore command in your report. The owner decides when a saved copy can go.
