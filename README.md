# Skills for Orca Chat

Run `./install` from the main checkout to make these skills available to Claude, Codex and Antigravity in Orca Chat. Follow any setup steps the installer prints.

To make a Claude Code session the Architect, type `/crew` and what it should own. Codex and Antigravity use the same skill, and none of them needs extra setup:

```text
/crew own the export bug, from diagnosis to a reviewed fix
```

The crew is the Architect and the workers it opens through Orca for a job. `/crew` comes with a `crew` command and hooks that keep the Architect in its role. The repository also holds skills for handing off sessions, writing, reviewing pull requests and cleaning up Git worktrees.

[Working guide](AGENTS.md) · [Skills](.agents/skills/)
