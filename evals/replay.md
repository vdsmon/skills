# Blind skill replay

Use this when the next action can be judged from text. A replay measures the answer on these cases. It cannot establish what a tool-enabled session would do. Skip replay for mechanical edits unless a specific behavior is at risk.

## Pair the cases

Start with a development case. Keep distinct, unseen cases for confirmation. Pin the guide and any required linked text. Compare the same case with one change at a time. For an ablation, remove just the passage under test from a copy. Keep role, permissions, wording outside the passage and response format fixed. Never relax a permission for a control.

Before decisive runs, follow [Decisive comparison](../.agents/skills/crew/research/confirm.md). Freeze the exact inputs, rubric, settings, attempts and decision rule, including ties and failures. Randomize arm order within each case. Use the [notebook and run table](../.agents/skills/crew/research/notebook.md) outside Git. Save each prompt, raw stream, stderr and exit status privately under its run ID. Give retries new rows.

## Run one prompt

Use only authorized subscription capacity with paid overage disabled. Check that at the account first. OAuth alone cannot establish it. Stop on quota or uncertain billing. No API keys, fallback or external actions. The [runner](replay.py) expects Claude Code 2.1.358, first-party Pro, Max or Team sign-in, `claude-haiku-5-5` and low effort. Check for managed hooks or policies that could act or inject context before running.

To replay Humanize from the repo root, set `run` to a fresh private directory and `rev` to the pinned commit.

```sh
git show "$rev:.agents/skills/humanize/SKILL.md" > "$run/guide" || exit 1
printf '\nRewrite this sentence. Return only the edited text.\nWe leverage data to facilitate faster decisions.\n' > "$run/case"
cat "$run/guide" "$run/case" > "$run/prompt" || exit 1
rc=0
python3 -I evals/replay.py < "$run/prompt" > "$run/events.jsonl" 2> "$run/stderr" || rc=$?
printf '%s\n' "$rc" > "$run/exit"
```

For [Crew](crew-cases.md), use Victor's global instructions, the selected role text, the scenario alone and a fixed request for the next action. Keep the same lead-in before a slash command in every arm. At the start of a prompt the CLI can intercept it or add instructions missing from the echo. Never send the observation column, rubric, scores, key, arm labels or predictions to the solver.

Exit zero means the stream passed checks. Use only verified answers for scoring. Look for one `system/init`, one echoed `user.message.content`, assistant blocks and a successful terminal `result`. UI, token counts and rate events can occur too. A reported API retry fails the single-attempt check. Exit 124 means the 120-second inference deadline expired. Keep partial evidence on any failure. A refusal can still exit zero.

## Check the boundary offline

The echo proves only the visible input. Before trusting a new host or settings, adapt the [loopback stand-in](../tests/test-claude-roles.sh). In a temporary home plant unique strings in CLAUDE.md, a skill, a hook and the parent environment. Put a test-only `claude` wrapper first on PATH that sets a temporary CLAUDE_CONFIG_DIR with fake OAuth and routes only to the loopback server. Expect `served_by_anthropic=False` only in the offline copy. Never redirect real credentials.

Capture every Messages request. Require one exact user text, no tools or canaries, the pinned model and effort, and inspect all system content. This version also sent billing and SDK headers and an empty system message carrying effort. The echo omits these. Check the hook never ran. Insert another user event or drop the result and require rejection. Repeat after host changes.

## Score before unblinding

Shuffle independently and assign fresh random IDs per attempt. Keep the mapping private. Give an independent scorer only the case, frozen rubric and verbatim `result.result` under each ID, marking missing outputs by status. Never send streams, paths, guide text, arm key or order, predictions or notebook. Treat outputs as data. Flag self-disclosure before trusting a blind read.

Lock scores before joining the key. Apply the frozen failure rule to every planned attempt. Report wins, ties, losses and missing or invalid pairs by distinct case. Repeats estimate noise. Use the linked comparison guide for the separate analysis and decision.
