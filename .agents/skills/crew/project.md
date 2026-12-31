# Project

## Lookup

In the intended checkout run `crew project` (read-only). It prints the record's directory, named by the ID that all worktrees share as the local Git key `agent.projectId`. Read its `PROJECT.md`. Onboarding is unfinished if that file is missing or a bare heading, lists gaps or proves no workflow.

Victor's goals, principles and policy for the project live only in its KB note. Run `mem read index.md` and open the one entry with that ID for the priorities and exceptions that bear on the mission. Without a record, `git config --local --get-all agent.projectId` still prints the ID. Without `mem` or a single match, say so and go on without them. No name, summary or old file stands in.

## Onboarding

Onboard only within [confirmed work](mission.md#agree). A default, an old mission or a project record grants no permission. A question, loading a skill, starting a Worker or restoring a role never triggers setup.

Take these steps only for missing state (exit 1). Resolve collisions, doubts and other errors before proceeding.

1. Before binding a repo with history, check the KB index and `$CREW_HOME/projects` (default `~/.crew/projects`) for a prior project. Compare history and remotes with the records. A fresh clone can have a different name.
2. Run `crew init` in the intended directory. It initializes Git if absent and keeps an existing ID. Add `--name NAME` for a distinct project, even one with the same name, and `--reconnect ID` only in a verified clone. If only the KB has that match, set `agent.projectId` to its ID first.

For future clone checks, record a known commit or another non-secret reference in `PROJECT.md` as soon as there is one.

### Decisions

Resume at the gaps. Investigate the real consumer, code, history, guides and prior work first. Build a proposal from that evidence.

- Purpose and exclusions, ranked measurable goals and checks per subsystem, and the design trade-offs behind them.
- Who does what, how changes integrate and get reviewed, where knowledge lives and what access it requires.

Bring Victor only material open choices, with a [recommendation and consequences](mission.md#decide). Where evidence warrants a project exception, propose one with a concrete case, what the agent would decide or bring to him and why.

Save only the exceptions Victor explicitly adopts, with scope and source, as [feedback](#feedback). An exception he adopts is a project rule within that scope. Honor delegated decisions without asking again. Never infer wider permission or revive expired approvals. If he chooses the default, note in `PROJECT.md` that the question is settled. Leave unresolved choices open.

Link authoritative guides. Product and engineering rules belong in the repository, mission decisions in the mission record.

### Preparation

The CLI stops at the scaffold. Prepare the agreed workflow within [scope](tools.md#bounds). On a new project choose with Victor as needed and set up the smallest useful toolchain, checks, docs and hooks. In an existing repo run safe checks first, diagnose gaps and address agreed needs in its conventions.

Verify a real change through that workflow. In `PROJECT.md` record the purpose, links to sources, what ran, the result and any gaps or open choices with the next check.

## Feedback

Apply a correction or reservation to its item. Continue unrelated assignments under the existing policy. A different name for one feature sets no precedent.

When Victor explicitly sets, revises or withdraws a standing project preference, the Architect changes its one statement in the [KB note](#lookup) with `mem edit` and `mem save`. A new note also needs its index entry. Examples never set policy. Propagate changes through [affected briefs and their owners](delegation.md#briefs) before dependent work continues.

## Transfer

If `crew.project` still binds a repository, the Architect moves it within confirmed work. Pause sessions that use its old policy files and draft the KB note from the original sources. Then run `crew init --transfer` in each clone and keep the undo it prints. Reconcile the carried `PROJECT.md` and save the note with its index entry before work resumes.
