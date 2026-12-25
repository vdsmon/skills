# Skills for Orca Chat

Run `./install` from the main checkout to make these skills available to Claude, Codex and Antigravity in Orca Chat. Follow any setup steps the installer prints.

To make a Claude Code session the Architect of a mission, type `/crew` and what it should own. Codex and Antigravity use the same skill, and none of them needs extra setup:

```text
/crew own the export bug, from diagnosis to a reviewed fix
```

The Architect agrees the mission with you once, then runs it through the agents it opens in Orca. `/crew` comes with a `crew` command and hooks that bring the role and the mission back after a compaction. The repository also holds skills for handing off sessions, writing, reviewing pull requests and cleaning up Git worktrees.

[Working guide](AGENTS.md) · [Skills](.agents/skills/)
