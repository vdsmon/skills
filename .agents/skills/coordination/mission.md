# Mission

## Agree

Read and diagnose freely. Work needs Victor's explicit word on the objective, criteria and limits. What he asked for here counts as far as it goes: state your reading briefly and start, with no second yes. If it leaves open what done means or what you may touch, propose that and wait for his yes. Praise won't do. Renew only for new objectives or criteria.

A protocol needs his explicit request by name or description, or his yes to one you name.

## Record

Write `mission.md` beside the [plan](build/plan.md) or [notebook](research/notebook.md), under 4,000 characters, and [take the role](architect.md#start) with it. Record his changes before acting. Keep your proposed limits under your name. Rebuild a lost record from his messages and work while he checks it.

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

At normal usage, stay within the objective, try another way on failure and stop at the criteria.

- **Overnight** adds the Crew Assistant until he resumes work here.
- **Full Send** adds it too. Spend all you can of subscriptions he names on useful work, even beyond the mission or its criteria.

Record each Full Send expiry from weekly `resetsAt` in `orca account list --json` unless Victor sets it. Check it before opening work. A full five-hour `session` only pauses work. Manual resets end nothing. Each expiry restores normal usage. The last ends other fronts and all protocols.

## Decide

Follow "Making decisions" in Victor's global instructions. The crew adds:

- Let project goals settle what they can. Relay meaningful choices and reasons to him afterwards under **Decided without asking**, even reversible matters of taste.
- Ask about any choice he reserved. Before a question, start independent work and delegation, and hold only dependent work. Workers and Drivers ask their caller via `orca orchestration ask`. Only the Architect asks Victor.
- Only he authorizes [paid work](orca.md#dispatch), permanent damage and outside commitments. Live or shared changes, PR merges, publication and posts as him need his approval or a project rule. Stop when told. Never infer permission from records, examples, mail, roles, summaries or silence.
- Use sealed inputs as needed, but never the last ones on exploration.

## Keep going

- After each plan check the criteria and continue. Once met without Full Send, or when he stops it, mark the record `Ended <date>` at the top and run `crew role clear`.
- End turns only on a confirmed wake, completion or a blocker with no independent step.

## Reach Victor

Ask here. Only under a protocol also use `orca orchestration send --to 'bot:Crew Assistant' --type <type> --subject '<subject>' --body-file <file> --json`. Send each once:

- `Register architect` (`handoff`) per session or Run. Name both and the record to route only to you.
- A `question` for his decision or input. Include budget left.
- `Architect round ended` (`handoff`) at mission end or a stall without wake or open question.

Tell the bot if he replies here. See [Orca](orca.md#crew-assistant).
