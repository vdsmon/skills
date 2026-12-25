---
name: feedback
description: Applies Victor's feedback about the crew (the Architect, a Driver, a Worker, a review), a grilling, another skill or a `crew` script directly to the skills repository, from any session. An Opus worker makes the change, another model family reviews it, and it ships once a review leaves nothing to fix. Use when Victor gives feedback on any of these, or says yes to applying it.
argument-hint: "[what should behave differently]"
---

# Feedback

Victor wants the crew or one of these skills to behave differently. Turn what just happened into one change to the `skills` repository and ship it. A review that leaves nothing to fix is the only gate: do not ask him to confirm the merge.

**His words:** $ARGUMENTS

## 1. Find the cause

You were there, so take it from the conversation:

- **What happened,** in two or three sentences, with what was being done at that moment.
- **His exact words,** quoted.
- **What he wanted instead.** Ask him one question only when his intent is genuinely unclear.

The main checkout is the first path in `git -C "$(crew root)" worktree list`. Run `git fetch origin` there and read the skill or script as it is on `origin/main` (`git show origin/main:<path>`), because the local files can be behind. Then settle the change:

- **Cause.** One line, checked against that text. Several complaints can share one cause, and one cause gets one change. When a rule already covers the case and did not hold, find out why instead of saying it again.
- **From-scratch test.** Would the text we would write today carry this, and where? Put it there, replacing what it corrects, never as a patch at the end. Prefer a script or a check over prose when one can hold the rule.
- **Home.** A rule that holds in any session belongs in Victor's global instructions, not in this repository. Show him the exact text and write it there only on his yes. The rest of this skill does not apply to it.

When no change passes the test, tell him why and stop.

## 2. Dispatch the worker

Follow the [shared Orca guide](../crew/orca.md#dispatch) to start one worker in its own child worktree, from `origin/main`:

```text
orca orchestration worker-start --worktree new-child --repo path:<main checkout> --base-branch origin/main --name <short-name> --agent claude --model <id from `crew model claude opus --id`> --effort high --spec-file <brief>
```

Write the brief to a scratch file with your file tool. It holds what you found in step 1 and asks the worker to:

- read `AGENTS.md`, then make the change once, where the cause lives
- add a row to `evals/crew-cases.md` when the case is a real failure worth replaying
- run `mise run test`, and `mise run test:all` when a script, a hook or a shell suite changed
- commit on its branch with the trailer `Agent: claude`, and push nothing
- report the commit, the test output and its judgment calls

The repository is public. Keep project, client and personal details out of the change, the eval row and the commit message.

End your turn, or carry on with the work in hand. Orca wakes you.

## 3. Review

Read the diff yourself. Then write a purpose file outside the checkout, with one sentence on what the change is for, and run:

```bash
crew review diff <purpose-file> <worktree> origin/main <commit>
```

The trailer already excludes Claude. Add `--wrote <your family>` when you are another family and your brief dictated the wording. [Collect the answer](../crew/review.md) on the wake.

[Weigh each finding](../crew/build/INDEX.md#review-before-pushing) first.

- **Nothing to fix:** ship, also when you declined every finding. Record each reason in the purpose file.
- **A clear defect:** send it to the same worker and review again.
- **A question of direction:** bring Victor only that decision, with your recommendation, and hold the change until he answers.

## 4. Ship

Push the exact commit that was reviewed from the worker's worktree. This leaves the shared local `main` alone, whatever happens:

```bash
git push origin <commit>:refs/heads/main
```

- **Rejected because `origin/main` moved:** have the worker rebase and run the tests again, then push the rebased commit. Repeat the review first when the rebase had conflicts or the new commits touch the same rule.
- **Any other error:** the push may still have landed. Run `git fetch origin`, then `git merge-base --is-ancestor <commit> origin/main`, and push again only when that says no.

Once the commit is on `origin/main`, install it from the main checkout. That checkout must be clean and on `main`, with nothing in `git log origin/main..main`. Otherwise leave it as it is and tell Victor the change is pushed but not installed, and why.

```bash
git pull --ff-only && ./install
```

Follow any steps `./install` prints. Then release the worker and [remove its worktree and branch](../crew/orca.md#workspaces). Tell Victor in one line what shipped: the commit and what changed. Then go back to the work in hand.
