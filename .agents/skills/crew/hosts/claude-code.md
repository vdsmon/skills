# Claude Code host

- **After a compaction**, a SessionStart hook restores the role and the mission. If the restored text looks incomplete, or gives only a path, read that file whole before acting.
- **In a fork**, the session ID is new and no role follows. The same hook says so at the start and when to set it again.

A background command wakes this session when it ends, so use one for a plain wait such as `gh pr checks <n> --watch` and end your turn. Claude Code kills it after 30 minutes, or at the `timeout` you set, two hours at most. Monitor, for when each event matters, gets 30 minutes.

Both may only watch a [long job](../orca.md#long-jobs), never run it. Record the folder `crew job start` prints and run the wait in the background. If Claude Code ends the watch before the job, read the folder's `log` and start another.
