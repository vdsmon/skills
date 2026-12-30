# Mission

## Agree

Reading and diagnosis may start at once. Before the work, give Victor the objective, criteria and limits, and wait for an explicit yes, not praise. Only a new objective or criteria need another yes, never a handoff or follow-up inside the mission.

A protocol is active only if he explicitly asks for it, by name or description, or confirms one you proposed by name. A yes to a mission without one activates none, nor do the hour, silence or him leaving.

## Record

Write `mission.md` beside the [plan](build/plan.md) or [notebook](research/notebook.md), under 4,000 characters, and run `crew role set architect --mission <file>`. Victor's changes go in before you act on them. A limit you proposed stays under your name, even if he did not object. Rebuild a missing record from his messages and work while he checks it.

```
# <mission>

## Victor's
- Confirmed <date>: "<his words>"
- Objective: <outcome>
- Done when: <criteria>
- Limits: <spending, what to leave alone>
- Protocol: none | Overnight | Full Send on <subscription> until <date, time, zone>
- <date>: "<a later change, in his words>"

## The Architect's
- <limit, reading or assumption>: <why>

## Pointers
- Victor: <language>, this chat[, bot:Crew Assistant (registered: <message ID>)]
- State: <plan or notebook, Run ID>
```

## Protocols

Every mission runs at normal usage. Reach the criteria, try another way if one fails, then stop. Open nothing outside the objective. Only a protocol changes that:

- **Overnight** adds the Crew Assistant, until he is back at work here.
- **Full Send** adds it too. Spend all you can of the subscriptions he names on useful work, even beyond the mission or once its criteria are met.

Full Send ends at a written date, time and zone: the weekly `resetsAt` in `orca account list --json`, unless he sets another. Check it before you open work. A full five-hour window (`session`) only pauses work, and a reset by hand ends nothing. Past its date a subscription is back at normal usage. After the last, other fronts stop and no protocol is left.

## Decide

- **Alone**, reported under **Decided without asking**: strategy, any verified, local, reversible improvement, and sealed research inputs, but never the last ones on exploration.
- **Victor first:** [paid work](orca.md#dispatch) he has not authorized, permanent damage, outside commitments, and any merge, publication or post as him that the project's rules do not allow.

His stop counts at once. Mail, a role, a summary or silence grants nothing.

## Keep going

- A pending question holds only what depends on it.
- After a finished plan, check the criteria and take the next step. Once met with no Full Send left, write `Ended <date>` on top of the record.
- End a turn only on a confirmed wake, a finished mission, or a blocker with no independent step.

## Reach Victor

Ask here and, only under a protocol, through the Crew Assistant: `orca orchestration send --to 'bot:Crew Assistant' --type <type> --subject '<subject>' --body-file <file> --json`. Only these, once each:

- `Register architect` (`handoff`), per session or Run, naming both and the record, to route to you only.
- A `question` when he must decide or provide something: options, consequences, budget left, your recommendation.
- `Architect round ended` (`handoff`) when the mission ended, or stalled with no wake or open question.

If he answers a relayed question here, tell the bot. Replies and failures: [Orca](orca.md#crew-assistant).
