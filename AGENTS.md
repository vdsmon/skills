# AGENTS.md

Working guide for agents maintaining this plugin marketplace.

## Repository purpose

`vdsmon/skills` is a personal plugin marketplace for Claude Code and Codex. Each feature ships as one plugin, which may hold several skills (cc-wrap-up holds better-compact, handoff and close; thinking holds the modes of talking). It serves Victor's own workflows; others take it as inspiration, so nothing keeps backwards compatibility: a rename, a merge or a new format drops the old one, with no migration path and no reader for old files. There is no build and no package manager: plugins are Markdown skills, plus helper scripts and shell hooks where a plugin needs them. The one exception is cc-dazzle's vendor bundles, built on demand and committed.

## Layout and the marketplace contract

```
.claude-plugin/marketplace.json     # Claude Code marketplace: one entry per plugin
.agents/plugins/marketplace.json    # Codex marketplace: GENERATED, non-cc- plugins only
plugins/<plugin>/
  .claude-plugin/plugin.json        # Manifest (name, version, description, hooks): source of truth
  .codex-plugin -> .claude-plugin   # GENERATED symlink, non-cc- only; Codex reads .codex-plugin/plugin.json
  skills/<skill>/SKILL.md           # Skill prompt with YAML frontmatter
  skills/<skill>/agents/openai.yaml # GENERATED for user-only skills of non-cc- plugins
  skills/<skill>/scripts/*          # Optional helper scripts the skill calls
  hooks/*.sh                        # Optional event hooks declared in plugin.json (cc- only, or one per agent in a portable plugin)
  hooks/hooks.json, hooks.json      # A portable plugin's hooks for Claude Code and Codex, and at its root for Antigravity (see crew)
  hooks/hooks.json + register.ts(x) # Or a mod: a hooks module Claude Code runs in-process (cc- only, e.g. cc-keepwarm)
  agents/*.md                       # Optional subagent definitions, started as <plugin>:<name> (cc- only)
  scripts/*                         # Optional scripts the plugin's skills and texts share
  tests/test-*.sh                   # Optional offline test suite; tests/live-*.sh spend tokens
scripts/                            # sync-codex.sh, bump-plugin.sh, check.py, test-offline.sh
scripts/dazzle-vendor/              # Builds cc-dazzle's hooks/vendor bundles (mise run vendor:dazzle)
docs/                               # Repo notes that never ship, e.g. docs/experiments.md
evals/<skill>/                      # Eval fixtures kept out of the shipped plugin
```

You author `plugin.json` and the skills. `scripts/sync-codex.sh` (`mise run sync`) derives the rest, so never hand-edit a generated file:

- Each marketplace entry's `description` and `version` come from its `plugin.json`. The description gets one host note appended: "Portable across SKILL.md-native hosts." or, for cc- plugins, "Claude Code only." Write the description in `plugin.json` only, with no host note.
- `.codex-plugin` is a symlink to `.claude-plugin` (git mode 120000), so each plugin has exactly one `plugin.json` and the two hosts cannot drift.
- `.agents/plugins/marketplace.json` is the Claude marketplace minus cc- plugins, remapped to Codex's `source`/`policy`/`category` shape.
- `agents/openai.yaml` sets `policy.allow_implicit_invocation: false` for every non-cc- skill with `disable-model-invocation: true`. Codex ignores that frontmatter flag; the file hides the skill from Codex's model listing, and an explicit `$skill` call still works.
- The README plugin table: whole sentences of each `plugin.json` description, up to 170 chars.

cc- plugins are Claude-Code-only (mods, `` !`cmd` `` injection, `${CLAUDE_SKILL_DIR}`, session-JSONL parsing as their core). They get no `.codex-plugin` symlink and no Codex marketplace entry. Unprefixed plugins must work on any Agent Skills host. A portable plugin may carry hooks for each agent, as long as it works without them: its Markdown stays free of Claude-only syntax (`` !`cmd` ``, `${CLAUDE_SKILL_DIR}`, `${CLAUDE_PLUGIN_ROOT}`), `${CLAUDE_PLUGIN_ROOT}` appears only in hook declarations and hook scripts, and its scripts may read any agent's session variables and run any agent's CLI.

To add, rename or remove a plugin, or to flip its cc- prefix: the dir name, the `plugin.json` `name` and the marketplace entry's `name` must match, and the entry needs `source: ./plugins/<name>`. Then run `mise run sync` and commit what it changes. A skill's dir name under `skills/` is independent but usually matches.

## Checks and tests

- `mise run verify` runs sync, fails if a generated file changed, then runs `scripts/check.py`. check.py fails on a broken contract (above), a description over its cap, `when_to_use` on a user-only skill, or Claude-only syntax where a portable plugin may not have it (above). It warns on a SKILL.md over 100 lines.
- `mise run test` runs every offline suite (`plugins/*/tests/test-*.sh`). Run the suite of any plugin whose hooks or scripts you touch.
- CI (`.github/workflows/ci.yml`, on macOS because the hooks use BSD `stat` and `date`) runs sync, check.py and the offline suites on every pull request and on main.
- Each mod has a task that runs its validate and tests through the `claude` CLI, which CI does not have: `mise run test:keepwarm`, `test:autotitle`, `test:wrap-up`, `test:dazzle`, `test:quiet-watch` and `test:pitstop`. Run one after touching its mod or upgrading Claude Code.

## Anatomy of a skill

Frontmatter fields that change behavior:

- `name`: the slug that invokes the skill.
- `description`: what the skill does and when to use it, third person, 280 chars or fewer. Codex and other hosts read only this field, so name each distinct trigger once here.
- `when_to_use`: extra trigger phrases, appended to the description in Claude Code's listing (shared 1,536-char cap). It is ignored on `disable-model-invocation` skills; omit it there.
- `argument-hint` / `arguments`: autocomplete hint and named positional args for `$ARGUMENTS` / `$N` / `$name`.
- `allowed-tools`: pre-approved tool patterns (see `humanize`).
- `paths`: glob gate; auto-trigger only when matching files are open.
- `context: fork` + `agent`: run the skill in an isolated subagent.
- `disable-model-invocation: true`: user-only; it fires only on an explicit `/slash` call (on Codex, `$skill`, enforced by the generated `openai.yaml`).
- `user-invocable: false`: hidden from the `/` menu (background knowledge only).

Invocation policy: make misfire-prone or token-heavy skills user-only, so they fire only on an explicit call. Keep skills that should fire on their own when the moment comes (e.g. `grilling`, `humanize`) model-invocable. An edit or confirm gate inside the skill flow is not a reason to also block auto-fire.

The body is a prompt, not docs: second-person imperative. Keep this file and every SKILL.md concise, because each token is re-cached on every prefix invalidation.

**Plugin description** (`plugin.json`): the first sentence must stand alone in 170 chars or fewer, because it becomes the README row. The whole description is 300 chars or fewer. Mechanics go in SKILL.md, not the description.

**Progressive disclosure**: move reference content out of SKILL.md into sibling files (see `plugins/humanize/skills/humanize/references/`). Keep references one level deep: chains of `.md` -> `.md` -> `.md` cause partial reads. Aim for 100 lines or fewer in SKILL.md.

**Helper scripts**: put deterministic logic in `skills/<skill>/scripts/`, or in the plugin's `scripts/` when several skills share it, and have the skill call it (e.g. `plugins/cc-wrap-up/scripts/baseline.sh`). Otherwise the model re-interprets the prose on every run. A rule that matters and that agents follow unreliably also goes in the script the work passes through at that moment, not in one more line of prose: a check where the script can decide by itself, otherwise a reminder in its output that asks for a visible line (crew's `review.sh` does both).

**Dynamic context injection** (cc- only): `` !`cmd` `` inline or `` ```! `` fenced blocks in the skill body run shell commands, and their output replaces the placeholder before the model reads the skill. Use `${CLAUDE_SKILL_DIR}` for script paths, `$ARGUMENTS` / `$0` for user args.

**ultrathink**: the literal word `ultrathink` anywhere in the skill body switches on extended thinking for the turn when the skill fires. Use it on purpose, for analysis-heavy skills.

## Hooks

Hooks live in cc- plugins, or in a portable plugin that works without them (above). Rules for any new hook:

- **Opt-in.** A hook must not spend tokens or schedule work on its own unless that is the plugin's whole job, as with cc-keepwarm, where installing is the opt-in. Otherwise put it behind an explicit user action, such as a user-only skill. Either way, give it an off switch (`/keepwarm off`, or an env kill switch for a shell hook).
- **Output.** Hook stdout becomes a system reminder. Wrap it in a `<name-of-hook>` XML tag.
- **Measure directive wording.** A hook that only asks the model to do something must have its wording measured, not guessed. Given an ordinary first prompt, a model answers the user and skips the aside: the old cc-cache-keepalive directive scored 0/8 that way, created no cron at all, and showed no error. Lead with `REQUIRED SETUP`, order the steps ahead of the user's request, and keep it terse (a "why it matters" paragraph diluted it again). Re-measure any rewording with a live run, as `docs/experiments.md` #18 did.
- **State.** Keep it under `~/.claude/.<plugin>/` (a portable plugin: `~/.agents/.<plugin>/`), keyed by the session id. One unkeyed shared file leaks one session's state into another.
- **Exit codes.** Use `set -u`, never `set -eu`, and an explicit `exit 0` on every path. A `Stop` hook that exits 2 blocks stopping; a `UserPromptSubmit` hook that exits non-zero errors on every prompt.
- **Fail open, and write down which way that points** in a comment. For cc-keepwarm, a wasted ping is cheap and a cold cache is not, so a failed ping retries while a retry can still land inside the cache lifetime, and a timer that fires past the lifetime holds instead of paying a full rewrite.
- **`Stop`, never `SubagentStop`**, for a hook that should fire once per main-agent turn. `Stop` carries no `agent_id`, so it already fires for the main agent only.
- **Record measurements** (cache TTLs, billing, directive compliance) as rows in `docs/experiments.md`, not in new notes.

## Upstream-derived plugins

These plugins started as copies of other repos. Upstream is read, never merged: look at it from time to time, port by hand what is worth having, and name the source in the commit body as `ported from <repo>@<sha> (<version>)`.

- `mattpocock/skills`: crew's grilling started from its grilling, grill-with-docs and domain-modeling skills, and is now the crew's own text.
- `NahumLitvin/prismantis` and `pro-vi/cc-stretch`: cc-dazzle. Upstream is read, never merged: start from the "Last checked" versions in `docs/upstreams.md`, port fixes and useful or cool features with their upstream tests, leave out only what cannot apply or fights cc-dazzle's fixed look, then record both lists there and move the rows forward. Porting effort, a needed rewrite, or an existing button that does the same job are never reasons to leave a feature out. `hooks/vendor/` is built by `mise run vendor:dazzle` from `scripts/dazzle-vendor/` (upstream's build script with cc-dazzle's output paths, see `docs/upstreams.md`) and committed: the bundles are upstream's byte for byte, so rebuild them, never edit them.
- `xl0/grok-mermaid`: cc-dazzle's flowchart and state diagram drawer, `hooks/flow/`. Its parser, canvas and ranking remain; the placement and routing are cc-dazzle's own, held by the checks in `flow/checks.ts`. From upstream only parser fixes and new syntax are worth reading (see `docs/upstreams.md`).

## Shipping a change

- Every plugin change ships in the same pull request as its version bump: `mise run bump <plugin> [patch|minor|major]` (patch = fix or wording, minor = new behavior, new option or removed feature, major = breaking). Then run `mise run sync` and commit the plugin files together with the generated changes. A plugin edit without a bump is incomplete.
- A change under `plugins/crew/orca` also raises the version in its `orca-plugin.json`: `orca plugin update` installs only a newer version, so Orca would keep showing the old panel.
- Work on a branch and open a pull request. Never push to main.
- After a pull request merges, pull main in the main checkout, then run `mise run update <plugin>...` with each changed plugin. It updates Claude Code, and for a portable plugin also Codex and Antigravity, so every agent Orca launches runs the same version; for `crew` it runs `~/bin/update-crew` (with the same `CODEX_HOME` as Orca Chat), which also verifies that Codex trusts every enabled `crew@vdsmon-skills` hook (run it even for a change to a bundled hook script alone; zero approvals updated is still success). If a step fails, diagnose it and report any blocker. Tell the user when Claude Code is ready for `/reload-plugins`.
- No docs inside plugins: SKILL.md is the prompt, and separate docs rot and cost context. One exception: a plugin with a mod may ship one `README.md`, since no SKILL.md explains the mod's opt-in and config. Research notes, retros and experiment logs never ship; put them under `docs/` or another folder outside `plugins/`.

## Installing locally for testing

```
/plugin marketplace add /Users/victordsm/repos/personal/skills
/plugin install <plugin-name>@vdsmon-skills
```

When testing a branch through Orca Chat, install the branch build first. Then run `node ~/bin/trust-plugin-hooks.mjs crew@crew-branch` in the same `CODEX_HOME` if the test marketplace is named `crew-branch`. Use the installed plugin’s exact marketplace ID for other branch installs.

After you edit a SKILL.md, reinstall or restart the session: the marketplace caches skill content.

For tight iteration without reinstalling, copy the skill dir to `~/.claude/skills/<name>/` and edit it there; the harness re-reads it each session.
