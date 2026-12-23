# Claude Code host

What a new or resumed session has to know about itself:

- **After a compaction**, a SessionStart hook restores the role. If the restored text looks incomplete, re-read the role file whole before acting.
- **In a fork**, the session ID is new and no role follows. The same hook says so at the start and when to set it again.

Native background shell commands wake this session when they finish. Use one for a long run or `gh pr checks <n> --watch` and end your turn. No wait worker is needed. A hung command never wakes you, so run anything that should end on its own under a deadline, as in `timeout -k 30s 15m <command>`.
