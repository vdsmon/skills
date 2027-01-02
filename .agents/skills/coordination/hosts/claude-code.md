# Claude Code host

- **After a compaction**, a SessionStart hook restores the role and the mission.
- **In a fork**, no role follows, and the same hook says when to set it again.

A background command wakes this session when it ends, so use one for a plain wait such as `gh pr checks <n> --watch` and end your turn. It is killed after 30 minutes, or at the `timeout` you set, two hours at most. Monitor, for single events, gets 30. For a later date use `CronCreate` with `recurring: false`. It dies with the session.

Both may only watch a [long job](../orca.md#long-jobs), never run it. Record the folder `crew job start` prints and run the wait in the background. If Claude Code ends the watch before the job, read the folder's `log` and start another.
