# Checkpoint a Codex architect in Orca

For structured Codex chats, point Orca's Codex command override at the absolute path to `bin/lab-codex` in the **installed checkout**. Record the previous command for rollback. Keep `codex` and Python 3.10+ on PATH. Use the launcher directly, never as a replacement named `codex`. The installer leaves personal command preferences alone. A running app-server keeps its original launcher.

## Activate one question

The notebook must exist. From the workspace root, the appointed architect runs `crew role set --agent codex --notebook '<absolute notebook path>'` after verifying ownership. Checkpoints go to a private directory under `lab-compact/` in `CREW_HOME`. Its key is the resolved notebook path. A verified successor binds the same notebook and supersedes the previous thread. Review ownership in Orca first. Local files implement routing, never authorization.

The wrapper passes the original arguments to Codex. Because a chat can take the role mid-turn, it relays structured app-server traffic from launch. It only acts for an architect thread with a matching Orca session, root directory and current notebook binding. No global model or compaction overrides. CLI sessions bypass the relay. A native compaction can win a race with the checkpoint, especially after a large tool result. The ordinary role hook and latest durable record remain the fallback.

## Verify a checkpoint

At 90% of the reported window, the relay asks the active architect to save a private checkpoint. It defers during a final answer. Only a matching in-turn delivery, saved file, final marker and successful turn can request compaction. A stop, another user intervention, missing evidence or native compaction cancels that request. An uncertain delivery is never retried automatically.

After confirmed compaction the architect resumes in place. Above 40,000 retained tokens a portable checkpoint permits one successor in the same workspace. Work bound to this chat defers transfer. The threshold is an operating choice. Its effect on research quality is unmeasured.

Inspect `events` beside the checkpoint for trigger, delivery, acceptance and resume or handoff. Check the first action against the latest decision and remaining budget. Never commit local records. To pause, create `lab-compact/disabled` under `CREW_HOME` (default `~/.agents/.crew`). To revert, restore the prior Orca command for future launches. Run `python3 -B tests/test_lab_compact.py` for offline replay.

## Role marker and handoff settings

A session has one role in `$CREW_HOME/roles/<agent>-<id>`. The last `crew role set` replaces the complete marker atomically. If two hosts mark the same session ID, hooks stay silent. Selecting the role without `--notebook` clears checkpoint routing. Use the notebook command after verifying ownership to bind again. A summary or role marker never transfers approval.

The launcher resolves role files through `crew root`. A portable handoff uses the latest Astra that `crew model` resolves, at `max` or the closest lower effort it lists. Set `LAB_HANDOFF_MODEL` and optionally `LAB_HANDOFF_EFFORT` in the launcher environment to override. With no resolved or requested model it leaves the choice to Orca. Check the actual settings at takeover. These options apply only to a successor, never to research workers.
