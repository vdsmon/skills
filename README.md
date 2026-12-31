# Skills for Orca Chat

Run `./install` from the main checkout to make these skills available to Claude, Codex and Antigravity in Orca Chat. Follow any setup steps the installer prints.

When work needs a team, the agent you are talking to can bring one in. It stays in the conversation, answers for the result and holds the role of Architect until that mission ends. To ask for it yourself, type `/crew` and what it should own. Claude, Codex and Antigravity use the same skill, and none of them needs extra setup:

```text
/crew own the export bug, from diagnosis to a reviewed fix
```

The Architect takes the mission from what you asked, settles once what that leaves open, and runs it through the agents it opens in Orca. A `crew` command and hooks bring the role and the mission back after a compaction. The repository also holds skills for handing off sessions, writing, reviewing pull requests and cleaning up Git worktrees.

[Working guide](AGENTS.md) · [Skills](.agents/skills/)
