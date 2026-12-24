# Claude Code host

What a new or resumed session has to know about itself:

- **After a compaction**, a SessionStart hook restores the role. If the restored text looks incomplete, re-read the role file whole before acting.
- **In a fork**, the session ID is new and no role follows. The same hook says so at the start and when to set it again.

A background command wakes this session when it ends, so use one for a plain wait such as `gh pr checks <n> --watch` and end your turn. Claude Code kills it after 30 minutes, or at the `timeout` you set, two hours at most. Monitor, for when each event matters, gets 30 minutes at most.

Both may only [watch](../orca.md#operational-helpers) a job that could outlast them. Start it with `crew job start <command>` (a compound one as `sh -c '...'`), record the folder it prints and run `crew job wait <folder>` in the background. If the watch ends first, check the folder's `log` for progress and start another.
