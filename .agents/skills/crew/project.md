# Project

## Lookup

In the intended project directory run `crew project` (read-only). In the directory it prints, read `PROJECT.md` and the relevant `goals.md`, `principles.md` and `policy.md`. Use them to frame the mission. Missing, blank or scaffold-only files and an unproven workflow each mean onboarding is unfinished.

## Onboarding

Onboard only within [confirmed work](mission.md#agree). A default, an old mission or a project record grants no permission. A question, loading a skill, starting a Worker or restoring a role never triggers setup.

Take these two steps only if lookup reports a missing repository, key, directory or scaffold file. On collision, doubt or any other error, resolve the cause before proceeding. Never guess.

1. Before first binding a repo with history, check `$CREW_HOME/projects` (default `~/.crew/projects`) for a prior project under any name. Compare remotes and history with the records. A fresh clone can have a different name.
2. Run `crew init` in the intended directory. It initializes Git if absent. Use `crew init --name NAME` for a distinct project needing a safe name, `crew init --reconnect NAME` only for a verified match. Read the returned record as above.

### Decisions

Resume at the gaps. Investigate the real consumer, code, history, guides and prior work first. Build a proposal from that evidence.

- Purpose and exclusions, ranked measurable goals and checks per subsystem, and the design trade-offs behind them.
- Who does what, how changes integrate and get reviewed, what agents decide or escalate, where knowledge lives and what access it requires.

Bring Victor only material open choices, with a recommendation and consequences. Keep independent work moving. Link authoritative guides instead of copying them. Keep lasting goals and principles in their respective files, explicit policy in `policy.md` and mission decisions in the mission record. Leave unsettled choices open.

### Preparation

The CLI stops at the scaffold. Prepare the agreed workflow within [scope](tools.md#bounds). On a new project choose with Victor as needed and set up the smallest useful toolchain, checks, docs and hooks. In an existing repo run safe checks first, diagnose gaps and address agreed needs in its conventions.

Verify a real change through that workflow. In `PROJECT.md` record what ran, the result and any gaps with the next check. Resume there on the next pass.
