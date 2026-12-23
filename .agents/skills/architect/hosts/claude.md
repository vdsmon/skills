# Claude Code host

What a new or resumed session has to know about itself:

- **After a compaction**, a SessionStart hook restores the role. If the restored text looks incomplete, re-read the role file whole before acting.
- **In a fork**, the session ID is new and no role follows. The same hook says so at the start and when to set it again.
- **Started with `claude --bg`**, it inherits another terminal's Orca variables. A hook drops them from your shell, so Orca cannot tell who you are. When `CLAUDE_JOB_DIR` is set, take your handle from the dispatch, or find your own row by workspace and title in `orca terminal list --worktree current --json`. If two rows could be you, ask Victor. Pass it as `--from <handle>` to every `orca orchestration` command that takes it (`check` takes `--terminal`), and to `crew review` when you start a review or [take one over](../workers/review.md), where the review guide says `--from self`.

Native background shell commands wake this session when they finish. Use one for a long run or `gh pr checks <n> --watch` and end your turn. No wait worker is needed. A hung command never wakes you, so run anything that should end on its own under a deadline, as in `timeout -k 30s 15m <command>`.
