# Working on skills

Work directly on `main` in this repository. Start from a clean, current checkout with `git pull --ff-only`. Edit skills in `.agents/skills/<name>/`. Run `mise run test` locally, then commit the intended changes and push with `git push origin main`. Fix failures before pushing. Skip pull requests and remote CI unless explicitly requested.

After pushing, run `./install` in the main checkout and follow any steps it prints. It links the skills into the three agents’ directories and installs the crew command and hooks.

## Layout

- `.agents/skills/` holds one folder per skill. Give each skill a unique frontmatter name and write its prompt in portable Markdown. Refer to its helper scripts relative to the skill directory. A user-only skill needs both `disable-model-invocation: true` and `agents/openai.yaml` with `policy.allow_implicit_invocation: false`.
- `.agents/skills/crew/` is the team that one conversation coordinates. `SKILL.md` sends each session to its file. Every rule has one home there and the other files link to it. General judgment stays in Victor's global instructions. `scripts/check.py` caps the entry files and this guide at 3,500 bytes, so move detail to a linked guide instead of raising the cap. It also limits the total size of the Markdown instructions and of the test code. The Architect may raise a limit with the reason in the commit, and lowers it after a prune.
- `bin/crew` runs the shared commands. `crew project` finds the record of the local Git ID and `crew init` sets both for [onboarding](.agents/skills/crew/project.md). `crew role set` makes the session the Architect or a Driver of one mission file until `crew role clear`, and names what to read. `crew model` resolves current model IDs and efforts. `crew job` runs a long command detached and watches it for its end or a stall. `crew review` runs independent reads: `premortem` attacks the premise from primary artifacts before a big cycle, `plan`, `grilling` and `diff` read engineering work, and `method` and `analysis` are blind research reads. Keep a command’s implementation and review prompts in `bin/`.
- `bin/roles.py` keeps the session's role marker and puts together what the hooks deliver.
- `hooks/` holds the hook scripts and the event declarations in `claude.json`, `codex.json` and `antigravity.json`. Each fragment uses the host’s format and names its scripts relative to the repository root. Chezmoi installs the Claude fragment. The installer handles Codex and Antigravity.
  - `keep-role.sh` restores the role and its mission after a compaction in Claude and Codex, and tells a Claude fork that the role did not follow it.
  - `remind-role.sh` reminds Antigravity of both once per turn.
  - `CREW_KEEP_ROLE=0` turns off both.
- `tests/` holds the offline suites and fixtures. `test-claude-roles.sh` runs the installed Claude Code in a temporary home against a local stand-in for the API, so it spends nothing. `evals/crew-cases.md` holds scenarios to replay live after a change to a role. For blind comparisons and ablations of any skill, see [replay](evals/replay.md).

## Local checks

`mise run test` checks layout, invocation rules, command references, links and file paths in every skill, entry sizes and the Python tests. For anything else run `scripts/test-offline.sh`, which runs every offline suite, or only those you name, in parallel with a deadline. Live evals consume agent usage and run separately.
