# Project

## Lookup

In the intended project directory run `crew project` (read-only). In the directory it prints, read `PROJECT.md` and the relevant `goals.md`, `principles.md` and `policy.md` for the priorities and exceptions that bear on the mission. Onboarding is unfinished if files are missing, blank or just scaffolds, the workflow is unproven or the record lists gaps.

All worktrees share the local Git keys `crew.project` and `crew.projectId`. Keep the matching `.crew-id` with the project when moving or restoring Crew home.

## Onboarding

Onboard only within [confirmed work](mission.md#agree). A default, an old mission or a project record grants no permission. A question, loading a skill, starting a Worker or restoring a role never triggers setup.

Take these steps only for missing state (exit 1). Resolve collisions, doubts and other errors before proceeding.

1. Before binding a repo with history, check `$CREW_HOME/projects` (default `~/.crew/projects`) for a prior project. Compare history and remotes with the records. A fresh clone can have a different name.
2. Run `crew init` in the intended directory. It initializes Git if absent. Use `crew init --name NAME` for a distinct project needing a safe name, `crew init --reconnect NAME` only for a verified match. Read the returned record as above.

For future clone checks, record a known commit or another non-secret repository reference in `PROJECT.md` as soon as one is available.

### Decisions

Resume at the gaps. Investigate the real consumer, code, history, guides and prior work first. Build a proposal from that evidence.

- Purpose and exclusions, ranked measurable goals and checks per subsystem, and the design trade-offs behind them.
- Who does what, how changes integrate and get reviewed, where knowledge lives and what access it requires.

Bring Victor only material open choices, with a [recommendation and consequences](mission.md#decide). Where evidence warrants a project exception, propose one with a concrete case, what the agent would decide or bring to him and why.

Write only the exceptions Victor explicitly adopts and their scope in `policy.md`. An exception he adopts is a project rule within that scope. Honor delegated decisions without asking again. Never infer wider permission or revive expired approvals. If he chooses the default, writing `Crew defaults` there completes the policy. Leave unresolved choices open.

Link authoritative guides. Keep goals and principles in their respective files and mission decisions in the mission record.

### Preparation

The CLI stops at the scaffold. Prepare the agreed workflow within [scope](tools.md#bounds). On a new project choose with Victor as needed and set up the smallest useful toolchain, checks, docs and hooks. In an existing repo run safe checks first, diagnose gaps and address agreed needs in its conventions.

Verify a real change through that workflow. In `PROJECT.md` record the purpose, links to sources, what ran, the result and any gaps or open choices with the next check.

## Feedback

Apply a correction or reservation to its item. Continue unrelated assignments under the existing policy. A different name for one feature sets no precedent.

When Victor explicitly sets, revises or withdraws a standing project preference, add, update or remove that exception in `policy.md` under the [project directory](#lookup). Leave `Crew defaults` if he withdraws the last one. Examples never set policy. Propagate changes through [affected briefs and their owners](delegation.md#briefs) before dependent work continues.
