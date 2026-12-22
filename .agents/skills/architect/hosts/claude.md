# Claude Code host

A SessionStart hook with source `compact` restores the role after a compaction. If the restored text looks incomplete, re-read the role file whole before acting.

Native background shell commands wake this session when they finish. Use one for a long run or `gh pr checks <n> --watch` and end your turn. No wait worker is needed.
