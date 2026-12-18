# <plan name>

Phase: grilling. <grilling, awaiting approval, building, done or dropped, then one sentence on where the plan stands; set with crew plans>
Waiting on: <who or what>: <what for; this line is there only while the plan cannot move>
Repository: <written by crew plans hold>
Held by: <written by crew plans hold>
Page: <omit this line unless there is a published link>

## Principle

<One sentence the user approved.>

## What this is for

<Two or three sentences: what exists today, and what this plan makes true.>

## Terms

- **<word>** (<from the code, a teammate, a document, or coined here>): <what it means in plain words>. Agreed by the user on <date>.

## Decisions

- **<Title.>** <What was decided, and by whom.> Why: <the reason>.

## Every brief

<What every builder on this plan needs beyond the builder's own text: shared limits, who else is working where, and any decision on replacing old behavior. May be empty.>

## The ladder

- Rung 1 <name>
  - Runs: <what it runs>
  - Mocks or skips: <what it mocks or skips>
  - Cannot tell: <what it cannot tell>
  - Time and cost: <measured, or "not measured yet">
  - Built by: <Work item n; leave this line out when the rung exists>
- Rung 2 <name>
  - <...>

Done means: Rung <n>.

<Or, for a plan with no ladder, the section is this one line: None, because <reason>.>

## Work

### Work item 1 <title> (builder)

- For: <what this piece is for, in one or two sentences>.
- You own: <the files, and what is left to the builder>.
- Where: <repository, branch to start from, where files may be added and why only there>.
- Work, in order:
  1. <step>
- Limits: <each limit, with its reason>.
- Done when: <the rung this builder must pass, or, when the ladder is none, what passes; and what cannot be known yet, with its fallback>.
- After: <the work items this one waits on, as "Work item <n>", or nothing>.
- Runs with: <the items built at the same time, or none>.

### Work item 2 Ship (chief engineer)

- For: <where the change is used once it lands>.
- Where: <...>
- Work, in order: <the combined diff to the reviewer; the push and verification on the target, including a pull request, checks and merge where required, and post-delivery steps>.
- Done when: <...>
- After: Work item 1.

## Progress

<Written by crew plans progress on approval: one line per work item, "- Work item 1: not started." The closing step follows the last work item and is not one.>

## What the builders suggested

- <What a builder proposed, and what was done with it, with the reason.>

## What "approved" starts

Approving this plan covers: <paid runs, edits outside the repository, merges, anything outward>.

It does not cover: <what the user will approve separately>.

## Sign-off

<The chief engineer stands behind this plan, or names what it does not agree with, and what it is least sure of. A draft has no Signed line; the Approved line is added once he approves.>

- Signed: the chief engineer, <YYYY-MM-DD HH:MM>.
- Approved: Victor, <YYYY-MM-DD HH:MM>. "<his words>"
