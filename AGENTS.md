# Working on skills

Work directly on `main` in this repository. Start from a clean, current checkout with `git pull --ff-only`. Edit skills in `.agents/skills/<name>/`. Run `mise run test` locally, then commit the intended changes and push with `git push origin main`. Fix failures before pushing. Skip pull requests and remote CI unless explicitly requested.

After pushing, run `./install` in the main checkout and follow any steps it prints. It links the skills into the three agents’ directories, links the hook scripts into `~/.agents/hooks` and installs the hooks. It serves the Codex home that `CODEX_HOME` names, else `~/.codex`. Run it once for each home in use.

## Layout

- `.agents/skills/` holds one folder per skill. Give each skill a unique frontmatter name and write its prompt in portable Markdown. Keep a skill useful on its own: its description alone has to bring an agent to it, and what it does has one home that other skills link to. Keep helper scripts and their prompts in the skill and name them as `<skill-base-dir>/...`, which a check resolves. A user-only skill needs both `disable-model-invocation: true` and `agents/openai.yaml` with `policy.allow_implicit_invocation: false`.
- `coordination` holds what one conversation needs to lead others: roles, missions, briefs, plans and the local rules on top of Orca’s own skills, which own the mechanics. `role.py` records which mission a session coordinates, `model.py` resolves current model IDs and efforts, and `job.py` runs a long command detached and watches it. `review` gets reads from another model family and borrows the model and session lookup from `coordination/scripts`. General judgment stays in Victor’s global instructions.
- `scripts/check.py` caps this guide and the entry guides it lists at 3,500 bytes, so move detail to a linked guide instead of raising the cap. It also limits the total size of the Markdown instructions and of the test code. Raise a limit only with the reason in the commit, and lower it after a prune.
- `hooks/` holds the hook scripts and the event declarations in `claude.json`, `codex.json` and `antigravity.json`. Each fragment uses the host’s format and names its scripts as `hooks/<script>`, installed as `~/.agents/hooks/<script>`. Chezmoi installs the Claude fragment. The installer handles Codex and Antigravity.
  - `keep-role.sh` restores the role and its mission after a compaction in Claude and Codex, and tells a Claude fork that the role did not follow it.
  - `remind-role.sh` reminds Antigravity of both once per turn.
- What the skills write at run time stays outside this repository: missions in `~/.agents/missions`, role markers, jobs and the hook log in `~/.agents/state`.
- `tests/` holds the offline suites and fixtures. `test-claude-roles.sh` runs the installed Claude Code in a temporary home against a local stand-in for the API, so it spends nothing. `evals/cases.md` holds scenarios to replay live after a change to a guide. For blind comparisons and ablations of any skill, see [replay](evals/replay.md).

## Local checks

`mise run test` checks layout, invocation rules, links and file paths in every skill, entry sizes and the Python tests. For anything else run `scripts/test-offline.sh`, which runs every offline suite, or only those you name, in parallel with a deadline. Live evals consume agent usage and run separately.
