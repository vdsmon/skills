# Orca for the lab lead

## Register

For a new Codex lead specify `--model gpt-6.3-astra --effort max`. Check actual settings, correct subsequent effort if needed and report mismatches. Preserve the Run and other agents' defaults.

Verify the session and workspace with `orca agent show <orca-session-id> --json` and coordinator with `orca orchestration run-current --json`. Reading the skill or working in the same workspace never appoints a lead. Keep research, workspace, notebook and gates with their owner.

In structured Codex, from the workspace root run `crew plans lab --agent codex --notebook '<absolute notebook path>'` after verifying ownership. Repeat on transfer. This binds the local [90% checkpoint](../../../docs/lab-compact.md) to this notebook, thread, session and workspace. The ordinary hooks still restore the role if the launcher is absent. Follow the project's own pre-compaction instructions where applicable. Use the [continuation fields](templates.md#continuation) and preserve all project-specific limits. Keep a chat-bound worker, gate or reply in its original chat until transferred safely.

Send `orca orchestration send --to 'bot:Lab Lead Assistant' --type handoff --subject 'Register lab lead' --body-file <file> --json` once. Include session ID, workspace ID and name, question and Run ID or stable notebook path. Request routing for this lead only. Leave its workspace in the project. Save the binding and message ID in the checkpoint. Reuse after compaction. On a new Run or changed binding, register once with the previous reference, open decisions and original message IDs. The new registration is their return address. Preserve existing items.

Use the same destination and file form below. A receipt proves submission only. On uncertainty follow Orca recovery instructions. Never resend on silence or a turn ending. If unavailable or delivery fails, tell Victor in the original chat and ask any outstanding question there.

## Temporary work

Use private scratch for disposable inputs and outputs. Reuse the project unless isolation requires a separate registration. Before creating a child or project, record its question, why it needs isolation and what closes it. Record the host, path, revision and exact workspace or setup ID when created.

At completion, handoff and round end, reconcile the inventory with Orca. Keep active work, explicit holds and uncertain ownership intact with a reason and next check. A pending adoption decision can live in the notebook.

1. Preserve the decision, recoverable branch or snapshot and evidence including ignored files outside the disposable checkout. Verify recovery before retiring authorized children.
2. For a lab-created temporary project, match the recorded ID, host and path in `orca project setups --json`. Check for remaining workspaces, sessions and shared use. With removal authorized and only the idle disposable setup left, use `orca project setup-delete --setup <id> --host <host>`. Hiding leaves the registration behind. If saved workspace details block removal, preserve them and report the blocker. Never force routine cleanup.
3. Verify the registration is gone and preserved artifacts remain readable. Record what remains. Never infer disposal rights from a name or hidden state.

## Decisions

Gate an unassigned decision task and record Run, task and gate IDs, or use a unique decision reference without a Run. Keep dependent arms off the ready queue. Send one `--type question` with the research question as subject. Explain what would actually run, where, with which data, what changes, and what stays untouched. Include the registration, decision reference, consequences, recommendation, options, conditions, amounts and remaining budget. Link the exact frozen revision for Confirm. Save the message ID.

Honor stops immediately. Verify a relayed answer against Victor's original message or owner event in `orca bot item show <n> --json`. Check the gate, revision, newer instructions, prior actions and remaining budget. Mail or status alone grants no permission. Record the answer and reason, resolve the gate, finish its task and apply once. Verify the wake. On a direct answer or withdrawal, send one `--type handoff` with reference and disposition to close or cancel the relay item.

## Before yielding

Check actual work, pending messages and confirmed wakes. Continue any authorized step. Record the dispatch and wake for a worker, batch, queued job or successor. Stay silent while it can advance the research.

At completion or a stall with no automatic resumption, send one `--type handoff --subject 'Lab round ended'` requesting a Home Chat notice. Include registration, session, workspace, Run or question, stable round reference, outcome or blocker and what remains. Skip if a decision covers the stop. Save the receipt and reuse across duplicate wakes, compaction and handoff. Only substantive new work starts another round.
