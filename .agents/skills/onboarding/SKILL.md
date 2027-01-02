---
name: onboarding
description: Sets up a project so that agents can work in it. Use only when Victor explicitly asks to onboard or set up a project, finish an onboarding, or reconnect a clone to its project, or to read or change a project's mem note in his conversation.
---

# Onboarding

Onboard only on Victor's explicit request, in the conversation with him. A question, a default, an old record, a loaded skill, a restored role, a failed lookup or other work never triggers setup.

## Project note

One private note per project holds Victor's goals, principles and policy for it, and what onboarding settled and proved. All worktrees of a repository share it through the local Git key `agent.projectId`. Only the agent that talks with Victor opens or changes it. Every other agent works from its brief and asks its caller for more.

In the intended checkout run `mem project`. It changes nothing.

- **It succeeds.** The note comes on stdout, its `revision:` and `path:` on stderr. Use the priorities and exceptions that bear on the work. Onboarding is unfinished if the note is a bare heading, lists gaps or proves no workflow: say so once and go on.
- **It ends with 8.** The project has no note. Say so once and go on.
- **It ends with anything else,** or there is no `mem`. Nobody knows whether there is a note. Report the error as printed and go on without it. Never call the project new or try to repair the note on the way.

None of these is a reason to set anything up. Nothing else stands in for the note.

## Start

With a note, resume at its gaps. Resolve any other error first. After an 8:

1. Look for an earlier record of the same project with `mem read index.md`. Compare history and remotes with what the record names, because a fresh clone has no ID and can have a different name.
2. In the intended directory run `mem init`. It initializes Git if absent, keeps an existing ID and publishes a scaffold. Add `--name NAME` for a distinct project, and `--reconnect ID` only in a clone you verified in step 1. Resolve a refusal instead of working around it.

A scaffold finishes nothing. For later clone checks, record a known commit or another non-secret reference in the note as soon as there is one.

## Decisions

Investigate the real consumer, code, history, guides and prior work first. Build a proposal from that evidence.

- Purpose and exclusions, ranked measurable goals and checks per subsystem, and the design trade-offs behind them.
- Who does what, how changes integrate and get reviewed, where knowledge lives and what access it requires.

Bring Victor only material [open choices](../coordination/mission.md#decide). Where evidence warrants a project exception, propose one with a concrete case, what the agent would decide or bring to him and why.

Save only the exceptions Victor explicitly adopts, with scope and source, as [standing preferences](#standing-preferences). An exception he adopts is a project rule within that scope. If he chooses the default, note that the question is settled. Leave unresolved choices open.

Link authoritative guides. Product and engineering rules belong in the repository, mission decisions in the mission record.

## Preparation

Prepare the agreed workflow within [scope](tools.md#bounds). On a new project choose with Victor as needed and set up the smallest useful toolchain, checks, docs and hooks. In an existing repo run safe checks first, diagnose gaps and address agreed needs in its conventions.

Verify a real change through that workflow. In the note record the purpose, links to sources, what ran, the result and any gaps or open choices with the next check.

## Standing preferences

Apply a correction or reservation to its item. Continue unrelated assignments under the existing policy. A different name for one feature sets no precedent.

When Victor explicitly sets, revises or withdraws a standing project preference, the agent that talks with him changes its one statement in the note, with `mem edit`, `mem check` and `mem save`. Anyone else proposes the change to their caller and goes on. Propagate it through [affected briefs and their owners](../coordination/delegation.md#briefs) before dependent work continues.
