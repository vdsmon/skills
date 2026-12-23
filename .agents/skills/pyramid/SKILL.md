---
name: pyramid
disable-model-invocation: true
description: Asks one question of a diff or a small change. Can anything here move up the Trellis pyramid, so the next person relies less on memory or manual judgment? Any single step counts.
argument-hint: "[diff, commit range, file or rule; the current change by default]"
---

# Can anything move up?

**Look at:** $ARGUMENTS

With no target, take the current change: the uncommitted diff, or the branch against its base when the tree is clean.

The layers, strongest first: codebase and API shape, static analysis and tests, verification artifacts, thin prose, human review. Find what this change still asks someone to remember, notice or check by hand, and see whether a higher layer can hold it. One step is worth having. A comment can become a clearer name or a type, a warning in a guide can become a test, and a manual check can leave a saved output.

## A move worth making

Name all three in a sentence or two:

1. **The failure.** The ordinary edit or input that goes wrong today, and what happens. It can be seen or plainly reachable, and once is enough. "Someone could misuse this" is not a failure.
2. **The smallest replacement.** Prefer changing a shape or extending an existing check to adding a new one. It must cost less to keep than the failure costs.
3. **The proof.** Show that it catches the failure: the check fails on the bad edit and passes on the good one, or the bad edit can no longer be written. A clearer name does neither. It is still a step up when it makes the mistake easier to notice, so claim only that.

Then look at the instruction it replaces. Delete it when the new layer covers all of it. If it also holds a reason or a case the check misses, keep only that part.

## What to do with it

- During your own work, make the move when it is small and inside the scope you were given. Otherwise name it in your report. It carries no authority to widen the change or skip an approval.
- When someone only asks the question, answer it and change nothing.
- When nothing qualifies, say so in one line and carry on. That is a normal answer and never holds up the change.

Stay on this change. For a whole subsystem or repository, suggest a [Trellis audit](../trellis-audit/SKILL.md).
