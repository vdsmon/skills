# Working on skills

Edit the skill in `.agents/skills/<name>/`. In this repository, merge your PRs automatically once checks pass and review findings are resolved, unless the user asks you to hold. Verify the PR still points to the commit you checked.

If GitHub reports that no hosted runner picked up a job and no steps ran, skip that job and merge without waiting for a retry. This exception never covers a failed test.

Once the change lands on main, run `git pull --ff-only` and `./install` in the main checkout. If the installer stops, follow the steps it prints. It links this checkout into the three agents’ skill directories and installs the crew command, hooks and Orca panel.

## Layout

- `.agents/skills/` holds one folder per skill. `.claude/skills` links to `../.agents/skills`. Give each skill a unique frontmatter name and write its prompt in portable Markdown. Refer to its helper scripts relative to the skill directory. A user-only skill needs both `disable-model-invocation: true` and `agents/openai.yaml` with `policy.allow_implicit_invocation: false`.
- `bin/crew` runs the shared commands `crew plans`, `crew review` and `crew feedback`. Keep a command’s implementation and review prompts in `bin/`. After Orca delivers a review, run `crew review collect <folder>` and read the saved answer.
- For optional 90% checkpoints in structured Orca lab leads, follow [the launcher guide](docs/lab-compact.md). Keep personal command overrides out of the shared installer.
- `hooks/` holds role reminders and the event declarations in `claude.json`, `codex.json` and `antigravity.json`. Each fragment uses the host’s format and names its scripts relative to the repository root. Chezmoi installs the Claude fragment. The installer handles Codex and Antigravity. To trace a live reminder, put the expected text in `~/.agents/.crew/hook-marker` and remove the file after the check.
- `orca/` holds the crew plans panel. Raise the version in `orca/orca-plugin.json` on every change under `orca/`. The installer updates the panel to a newer version and reinstalls the same version when its source points to another checkout. This is the only version in the release flow.
- `tests/` holds the offline suites and fixtures. `docs/` holds the crew's design and past measurements. `evals/crew-cases.md` holds scenarios to replay live after a change to a role.

## Testing and shipping

Run `mise run verify` for layout, portable syntax and command references. Run `mise run test` for the offline suites and `mise run test:crew-panel` after a panel change. Live evals consume agent usage and run separately.

Run `mise run portability` to check [Agent Skills frontmatter](https://agentskills.io/specification). CI shows the change in counts against the PR base. Portable headers pass as written. Adaptable headers pass after dropping `argument-hint` and folding `when_to_use` into the description in memory. Preserve harness-dependent fields such as invocation rules, tool lists and path filters. Only invalid headers or missing skills fail the report. It does not test runtime behavior. Both the report and `mise run test:portability` use `uv` to fetch a pinned copy of `skills-ref` on first run.

To try an edit before merging, start a Codex or Antigravity chat in the worktree and invoke the skill by name. Tell a Claude chat to follow the edited SKILL.md by its path. The installed `crew` selects the branch copy when the current worktree belongs to this repository and provides `bin/crew`. Hooks use the same selection for the role text. Other worktrees and repositories use the installed copy.
