# Skills for Orca Chat

Run `./install` from the main checkout to make these skills available to Claude, Codex and Antigravity in Orca Chat. Follow any setup steps the installer prints.

To make a Claude Code session the Architect, type the role and what it should own. Codex and Antigravity use the same skill, and none of them needs extra setup:

```text
/architect own the export bug, from diagnosis to a reviewed fix
```

The crew skills share the `/architect` role, a command and role reminders. The repository also holds skills for handing off sessions, writing, reviewing pull requests and cleaning up Git worktrees.

[Working guide](AGENTS.md) · [Skills](.agents/skills/)
