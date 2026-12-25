# Project tools

The crew knows no project, so notice a gap in the project's own tools and close it without waiting to be asked. The signs are a claim nobody can check cheaply, a step redone by hand, a failure that reached the consumer unseen, or domain knowledge every new agent has to rediscover. One important gap is enough, unless the tool would cost more than it saves.

## Choose the smallest form

Look first at what the project, its dependencies and the installed skills already offer, then pick:

- **A throwaway probe** in scratch for a question asked once. Delete it after the answer.
- **A repository command** for mechanical work that will recur, in the language and task runner the project already uses.
- **A project skill** for a recurring workflow that needs judgment, with any mechanical step in a script it calls.
- **A ratchet** for something that keeps growing back, such as instruction size, test code or silenced type errors: a check in the project's own suite that holds the value of the day plus one or two percent. Raise it with the reason in the commit when the growth is worth it, and lower it after a cleanup. Count only what is the same on every machine, so no suite times.
- **An outside tool or skill** when it fits better than your own.

## Bounds

A tool is part of the work you already own, under the same limits and the project's own rules. Keep it inside that project. Installing globally, using credentials or touching another project is [Victor's call](mission.md#decide).

Before adopting outside material, read its source, scripts and install hooks for what they run, send and write, and check that the license allows this use. Do not run it to find out. Pin the revision, keep the license and origin with it, and take only the part you need.

## Keep only what proves itself

Try the tool on the real case that exposed the gap, including an input it must reject when it is a check. Then have its actual consumer use it from the written instructions alone. Name it where the next agent already looks: the project's guide, its task list or the skill's description. Remove it when nothing uses it.
