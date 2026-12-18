# Working on skills

Work directly on `main` in this repository. Start from a clean, current checkout with `git pull --ff-only`. Edit skills in `.agents/skills/<name>/`. Run `mise run test` locally, then commit the intended changes and push with `git push origin main`. Fix failures before pushing. Skip pull requests and remote CI unless explicitly requested.

After pushing, run `./install` in the main checkout and follow any steps it prints. It links the skills into the three agents’ directories and installs the crew command, hooks and Orca panel.

## Layout

- `.agents/skills/` holds one folder per skill. `.claude/skills` links to `../.agents/skills`. Give each skill a unique frontmatter name and write its prompt in portable Markdown. Refer to its helper scripts relative to the skill directory. A user-only skill needs both `disable-model-invocation: true` and `agents/openai.yaml` with `policy.allow_implicit_invocation: false`.
- `bin/crew` runs the shared commands `crew plans`, `crew review` and `crew feedback`. Keep a command’s implementation and review prompts in `bin/`. Use `crew review method` and `crew review analysis` for [blind lab reads](.agents/skills/lab-lead/workers.md#independent-reads). After Orca delivers a review, run `crew review collect <folder>` and read the saved answer.
- The [shared Orca guide](.agents/skills/builder/orca.md) covers execution, resumption and quota fallback. `bin/roles.py` resolves the last explicit session role for hooks and the relay. For optional 90% checkpoints in structured Orca lab leads, follow [the launcher guide](docs/lab-compact.md). Keep personal command overrides out of the shared installer.
- `hooks/` holds role reminders and the event declarations in `claude.json`, `codex.json` and `antigravity.json`. Each fragment uses the host’s format and names its scripts relative to the repository root. Chezmoi installs the Claude fragment. The installer handles Codex and Antigravity. To trace a live reminder, put the expected text in `~/.agents/.crew/hook-marker` and remove the file after the check.
- `orca/` holds the crew plans panel. Raise the version in `orca/orca-plugin.json` on every change under `orca/`. The installer updates the panel to a newer version and reinstalls the same version when its source points to another checkout. This is the only version in the release flow.
- `tests/` holds the offline suites and fixtures. `docs/` holds the crew's design and past measurements. `evals/crew-cases.md` holds scenarios to replay live after a change to a role.

## Local checks

`mise run test` checks layout, invocation rules, command references, crew links, entry sizes and the Python tests. For changes outside that coverage, run the relevant suite in `tests/`. Use `mise run test:all` for all offline suites or `mise run test:crew-panel` for the Orca panel. Live evals consume agent usage and run separately.
