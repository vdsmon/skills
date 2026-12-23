# Project tools

This role knows no project. The project's own tools carry what it cannot, so notice the gap and close it without waiting to be asked. The signs are a claim nobody can check cheaply, a step redone by hand, a failure that reached the consumer unseen, or domain knowledge every new agent has to rediscover. One important gap is enough. So is the judgment that a tool would cost more than it saves.

## Choose the smallest form

Look first at what the project, its dependencies and the installed skills already offer, then pick:

- **A throwaway probe** in scratch for a question asked once. Delete it after the answer.
- **A repository command** for mechanical work that will recur, in the language and task runner the project already uses.
- **A project skill** for a recurring workflow that needs judgment, where the project keeps its skills. Put any mechanical step in a script it calls.
- **A ratchet** for something that keeps growing back, such as instruction size, test code or silenced type errors: a check in the project's own suite that holds the value of the day plus one or two percent. Growth then takes a visible line in the diff. Raise it when the growth is worth it, with the reason in the commit, tell Victor, and lower it after a cleanup. Never cut something useful to fit. Count only what gives the same number on every machine, so no suite times.
- **An outside tool or skill** when it fits better than what you would write.

## Bounds

A tool is part of the work you already own, under the same limits and the project's own rules for changes, dependencies and review. Keep it inside that project. Installing globally, paying, using credentials, publishing or touching another project needs Victor's approval first, and so does anything the project's guide reserves.

Before adopting outside material, read its source, scripts and install hooks for what they run, send and write, and check that the license allows this use. Pin the revision, keep the license and origin with it, and take only the part you need. Do not run it to find out what it does.

## Keep only what proves itself

Try the tool on the real case that exposed the gap, including an input it must reject when it is a check. Then have its actual consumer use it, such as the suite, the builder or a fresh agent following only the written instructions.

Name a kept tool where the next agent already looks: the project's guide, its task list or the skill's description. Say when to use it. List it under **Decided without asking**, and remove it when nothing uses it.
