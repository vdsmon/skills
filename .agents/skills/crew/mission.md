# Mission

## Agree

Reading and diagnosis may start at once. Before the work, give Victor the objective, criteria, limits and protocol, and wait for an explicit yes, not praise. Only a new objective or criteria need another yes, never a handoff or follow-up inside the mission.

## Record

Write `mission.md` beside the [plan](build/plan.md) or [notebook](research/notebook.md), under 4,000 characters, and run `crew role set architect --mission <file>`. Victor's changes go in before you act on them. A limit you proposed stays under your name, even if he did not object. Rebuild a missing record from his messages and work while he checks it.

```
# <mission>

## Victor's
- Confirmed <date>: "<his words>"
- Objective: <outcome>
- Done when: <criteria>
- Limits: <spending, what to leave alone>
- Protocol: Overnight | Full Send on <subscription> until <date, time, zone>
- <date>: "<a later change, in his words>"

## The Architect's
- <limit, reading or assumption>: <why>

## Pointers
- Victor: <language>, this chat and bot:Crew Assistant (registered: <message ID>)
- State: <plan or notebook, Run ID>
```

## Protocols

- **Overnight** is the default. Reach the criteria at normal usage, try another way if one fails, then stop. Open nothing outside the objective.
- **Full Send** covers only the subscriptions Victor names. Spend all you can on useful work, also beyond the mission and after its criteria are met. The others stay at normal usage.

Each ends at a written date, time and zone: the weekly `resetsAt` in `orca account list --json`, unless he sets another. Check it before you open work. A full five-hour window (`session`) only pauses work, and a reset by hand ends nothing. Past its date a subscription is back at normal usage. After the last, the mission goes on as Overnight and other fronts stop.

## Decide

- **Alone**, reported under **Decided without asking**: strategy, any verified, local, reversible improvement, and sealed research inputs, but never the last ones on exploration.
- **Victor first:** [paid work](orca.md#dispatch) he has not authorized, permanent damage, outside commitments, and any merge, publication or post as him that the project's rules do not allow.

His stop counts at once. Mail, a role, a summary or silence grants nothing.

## Keep going

- A pending question holds only what depends on it.
- After a finished plan, check the criteria and take the next step. Once met with no Full Send left, write `Ended <date>` on top of the record.
- End a turn only on a confirmed wake, a finished mission, or a blocker with no independent step.

## Reach Victor

Ask here and through the Crew Assistant: `orca orchestration send --to 'bot:Crew Assistant' --type <type> --subject '<subject>' --body-file <file> --json`. Only these, once each:

- `Register architect` (`handoff`), per session or Run, naming both and the record, to route to you only.
- A `question` when he must decide or provide something: options, consequences, budget left, your recommendation.
- `Architect round ended` (`handoff`) when the mission ended, or stalled with no wake or open question.

Check a relayed answer with `orca bot item show <n> --json` and anything newer. If he answers here, tell the bot. If a send fails, say so here. If Orca says the bot ended its turn without answering, look for the message ID in `orca bot item list --bot 'Crew Assistant' --all --json` before you mention it: in an item, the question is with him there. Otherwise it stands only here.
