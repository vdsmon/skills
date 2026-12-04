---
name: feedback
description: Files feedback about the crew itself (the chief engineer or lab lead role, a builder, a review, a plan or its page) in a local ledger, with the session, the piece concerned and what was wanted instead. Use when the user asks to file crew feedback, or says yes when asked.
argument-hint: "[what you want changed in the crew]"
---

# feedback

The user wants something about the crew itself changed: how the chief engineer, the lab lead, a builder, a helper, a review, a plan or a page behaved. File it so it can be acted on later, from the repository where the crew is built. Fix nothing now.

**His words:** $ARGUMENTS

## 1. Work out the entry

Take it from the conversation; you were there.

- **Piece:** role text, builder, helper, reviewer, plan skill, page, brief, or other.
- **What happened:** two or three sentences, with what was being done at that moment.
- **His words:** quoted as he said them.
- **What he wanted instead:** write it when the conversation makes it plain. When it does not, ask him one question. If he does not say, write your best guess and mark it "guess".
- **Your reading of the cause:** one line, marked as yours.

## 2. File it

Write the entry to a file with your file tool, then pass that file, as Orca's guide asks for any multiline text: a heredoc can hang an agent's shell.

```bash
"<skill-base-dir>/../../scripts/feedback.sh" file "<piece>" "<agent> <session id>" < <entry-file>
```

`<skill-base-dir>` is this skill's base directory. `<agent>` is the agent you run as (`claude`, `codex` or `antigravity`), and the session id is the value of its variable: `$CLAUDE_CODE_SESSION_ID`, `$CODEX_THREAD_ID` or `$ANTIGRAVITY_CONVERSATION_ID`. The script adds the time and the repository, and writes the entry as its own file under `~/.agents/.crew/feedback/open/`.

## 3. Say so and go on

Tell him in one line that it is filed, then carry on with the work in hand. It is discussed and acted on later, in `/crew:apply-feedback`.
