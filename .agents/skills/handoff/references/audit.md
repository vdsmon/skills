# Session audit

## Assess

Run the caller's baseline command in the working directory. If it is refused, use `git status --short` and `git log -5 --oneline`. Audit silently.

- Check the branch, upstream, unpushed commits, stashes and working tree. Identify unreviewed edits and distinguish real uncommitted work from scratch, including untracked files. Check repository rules and standing user instructions about commits and branches.
- Check the plans, state files and scratch notes the session used. Start with the baseline's list of ignored files changed since the last commit. Check whether they reflect progress and whether the next step of a skill or agent mid-task can be recovered from disk.
- List background jobs, monitors, watches, crons, loops, wake-ups and reminders. Read finished jobs' unread output. Mark an item stale only when you can verify its purpose is complete, for example when the PR it watches has merged or a reminder's time has passed. If in doubt, leave the item open.
- Check the task list for finished items still open, items no longer wanted and real open work. Identify unanswered messages from other sessions and what was asked.
- Identify what only the conversation holds, even when Git is clean. Include decisions and their reasons, rejected approaches and what failed, user preferences, debug findings, numbers and deadlines.
- Ask what a fresh agent would get wrong from the saved files alone. Look first at what the user corrected, which limits are temporary and what would reverse a decision. A missing reason is a better finding than a second copy of a rule.

## Save and tidy

Save real work first. Follow the calling skill's mode and destination for each finding.

- Commit real work locally, or stash it with a message describing its state when a commit does not fit. Keep scratch out of Git. Stage by path and follow the repository's branch, message and attribution rules. Create a new commit without amending or rewriting history. Describe unfinished work or pending tests in the message. If a hook rejects the commit, hold it back and say why.
- Sync plans and state files to the actual progress. Preserve background results before tidying what produced them.
- Stop stale monitors, watches, crons, wake-ups and loops, and background processes this session started whose purpose is complete. Mark finished tasks done, remove unwanted items from the task list and keep real open work.
- Hold back anything hard to reverse or outward-facing, including pushes, merges, opening PRs, sending messages and deleting or discarding files or changes. Hold back actions forbidden by repository rules or standing user instructions. Set aside secrets, environment files, large generated artifacts and edits whose purpose is unclear. Save the rest.
- Hold back starting a paid, long-running or background job, or stopping a job still doing work. Record pending fixes, questions and agreed next steps without advancing or rescoping them. Follow the calling skill's instructions for asking about held-back items.
