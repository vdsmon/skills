# Checkpoint a Codex lab lead in Orca

For structured Codex chats, point Orca's Codex command override at the absolute path to `bin/lab-codex` in the **installed checkout**. Record the previous command for rollback. Keep `codex` and Python 3.10+ on PATH. Use the launcher directly, never as a replacement named `codex`. The installer leaves personal command preferences alone. A running app-server keeps its original launcher.

## Activate one question

Follow [registration](../.agents/skills/lab-lead/orca.md#register) in the assigned lead. The notebook must exist. The binding command prints the private checkpoint directory. Its key is the resolved notebook path. A verified successor binds the same notebook and supersedes the previous thread. Review ownership in Orca first. Local files implement routing, never authorization.

The wrapper passes the original arguments to Codex. Because a chat can become a lead mid-turn, it relays structured app-server traffic from launch. It only acts for a marked lab thread with a matching Orca session, root directory and current notebook binding. No global model or compaction overrides. CLI sessions bypass the relay. A native compaction can win a race with the checkpoint, especially after a large tool result. The ordinary role hook and latest durable record remain the fallback.

## Verify a checkpoint

At 90% of the reported window, the relay asks the active lead to save a private checkpoint. It defers during a final answer. Only a matching in-turn delivery, saved file, final marker and successful turn can request compaction. A stop, another user intervention, missing evidence or native compaction cancels that request. An uncertain delivery is never retried automatically.

After confirmed compaction the lead resumes in place. Above 40,000 retained tokens a portable checkpoint permits one successor in the same workspace. Work bound to this chat defers transfer. The threshold is an operating choice. Its effect on research quality is unmeasured.

Inspect `events` beside the checkpoint for trigger, delivery, acceptance and resume or handoff. Check the first action against the latest decision and remaining budget. Never commit local records. To pause, create `lab-compact/disabled` under `CREW_HOME` (default `~/.agents/.crew`). To revert, restore the prior Orca command for future launches. Run `bash tests/test-lab-compact.sh` for offline replay.

## Role changes and handoff settings

A session has one role in `$CREW_HOME/roles/<agent>-<id>`. The last explicit selection replaces the complete marker atomically. A single old marker in `chiefs/` or `labs/` still works. If both exist, hooks and the relay stay silent until an explicit selection. A plain role selection clears checkpoint routing. Use the notebook command after verifying ownership to bind again. A summary or role marker never transfers approval.

The launcher resolves role files through `crew root`. A portable handoff uses the latest visible Astra from the local Codex model list at maximum effort. Set `LAB_HANDOFF_MODEL` and optionally `LAB_HANDOFF_EFFORT` in the launcher environment to override. With no listed or requested model it leaves the choice to Orca. Check the actual settings at takeover. These options apply only to a successor, never to research workers.
