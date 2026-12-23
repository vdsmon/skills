# Working on skills

Work directly on `main` in this repository. Start from a clean, current checkout with `git pull --ff-only`. Edit skills in `.agents/skills/<name>/`. Run `mise run test` locally, then commit the intended changes and push with `git push origin main`. Fix failures before pushing. Skip pull requests and remote CI unless explicitly requested.

After pushing, run `./install` in the main checkout and follow any steps it prints. It links the skills into the three agents’ directories and installs the crew command and hooks.

## Layout

- `.agents/skills/` holds one folder per skill. Give each skill a unique frontmatter name and write its prompt in portable Markdown. Refer to its helper scripts relative to the skill directory. A user-only skill needs both `disable-model-invocation: true` and `agents/openai.yaml` with `policy.allow_implicit_invocation: false`.
- `.agents/skills/architect/` is the one lead role, for research and engineering. Its `SKILL.md` stays small and links the `build`, `research`, `workers` and `handoff` guides and one host guide per agent. Open a guide only when the work needs it. `scripts/check.py` caps the entry files at 3,500 bytes, so move detail to a linked guide instead of raising the cap.
- `bin/crew` runs the shared commands. `crew role set` marks the session as the architect and prints its host guide. `crew model` resolves current model IDs and efforts. `crew review` runs independent reads: `premortem` attacks the premise from primary artifacts before a big cycle, `plan`, `grilling` and `diff` read engineering work, and `method` and `analysis` are blind research reads. After Orca delivers a review, run `crew review collect <folder>` and read the saved answer. Keep a command’s implementation and review prompts in `bin/`.
- The [shared Orca guide](.agents/skills/builder/orca.md) covers execution, resumption and quota fallback. `bin/roles.py` reads the session's role marker for the hooks.
- `hooks/` holds the hook scripts and the event declarations in `claude.json`, `codex.json` and `antigravity.json`. Each fragment uses the host’s format and names its scripts relative to the repository root. Chezmoi installs the Claude fragment. The installer handles Codex and Antigravity.
  - `keep-architect.sh` restores the role after a compaction in Claude and Codex.
  - `CREW_KEEP_ARCHITECT=0` turns off the role hooks, the one above and the one below.
  - `remind-architect.sh` reminds Antigravity of the role once per turn and adds the suggestion from `bin/context_health.py` when the context is large.
  - To trace a live reminder, put the expected text in `~/.agents/.crew/hook-marker` and remove the file after the check.
  - `drop-orca-identity.sh` puts `bin/orca-identity.sh` in front of every Bash command of a Claude session. That file is the one list of Orca variables a background session must not use, and `crew review` sources it too.
- `tests/` holds the offline suites and fixtures. `test-claude-architect.sh` runs the installed Claude Code in a temporary home against a local stand-in for the API, so it spends nothing. `evals/crew-cases.md` holds scenarios to replay live after a change to a role.

## Local checks

`mise run test` checks layout, invocation rules, command references, links and file paths in every skill, entry sizes and the Python tests. For changes outside that coverage, run the relevant suite in `tests/`. Use `mise run test:all` for all offline suites. Live evals consume agent usage and run separately.
