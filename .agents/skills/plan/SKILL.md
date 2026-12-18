---
name: plan
description: Turn a settled engineering design into a lean or full plan, agree on its scope, cut builder briefs and close the work.
---

# Plan

Use the [Chief's risk thresholds](../chief-engineer/SKILL.md#choose-the-path). Direct work needs no plan. Lean work uses a short plan agreed in chat, without a page unless requested. Full work uses a reviewed plan and a local page. Keep one source of truth. Never paste the plan or use plan mode.

## Write the plan

Use `~/.agents/plans/<name>/plan.md` or the configured `CREW_PLANS` root. Follow [the template](plan-template.md) for exact headings and fields. Preserve a grilling's approved principle verbatim, example, terms, checks and decisions. Return open questions to grilling. After a small grilling write the file yourself. A lean plan keeps the same checks and uses fewer words.

Use a kebab-case folder name up to 40 characters. Run `crew plans hold <plan.md> --agent <agent>` for a new plan in the target repository. A grilling's record is already held. Append `--agent <agent>` to every plans command below. Use `claude`, `codex` or `antigravity` for your own host. Let the command write status lines and Progress. Add a Page line by hand only for a published link.

- Keep the one-sentence principle, purpose, agreed terms and decisions with owner and why. Ask once for a missing reason. Check the principle against the example and hard cases.
- Answer **The ladder** with `None, because <reason>.` or the cheapest useful runs first. Include each rung's Runs, Mocks or skips, Cannot tell, Time and cost (measured or “not measured yet”) and Built by if missing. Build a missing lowest rung first unless it costs more than it saves. Name the deciding rung in `Done means: Rung <n>.` and in the item that runs it. Paid rungs are Victor's to start.
- Each **Work** item stands alone. Lead with what it is for. Give ownership, location, steps, limits with reasons, done condition, `After:` dependencies and concurrent `Runs with:` items. Builders name the rung they must pass when there is one. Keep **Every brief** even when empty. Include shared limits, compatibility and why each new test earns its place. The final item is [shipping](closing.md), owned by the Chief.
- Show exactly what approval starts and excludes, including writers, experiments and external effects. Sign what you stand behind. Leave a draft unsigned and name concerns. Explain any withdrawal before work starts.

## Review and agree

Before briefs run `crew review plan <plan.md>` for every full plan and lean plans coordinating two builders or parallel interfaces. Include previous authors. Follow [collection](../builder/orca.md#independent-review) and the [Chief's blocker rules](../chief-engineer/SKILL.md#review-before-pushing). Resolve findings before presenting.

Run `crew plans phase <plan.md> "awaiting approval"`. For lean plans show the principle, changes, dependencies, deciding check, sign-off and scope in one short chat block. For full plans [build and show the page](page.md). Get explicit approval for what was shown. Record his exact words on the Approved line and the version or chat reference and later agreements below it. Reopen affected approvals on scope change.

## Build

1. Run `crew plans phase <plan.md> building` and `crew plans progress <plan.md>`. Repeat progress when items change. Run `python3 "<skill-base-dir>/scripts/cut_briefs.py" <plan.md> <out-dir>` from this skill for both plan sizes.
2. Follow [Orca dispatch](../builder/orca.md#dispatch). Use `orca orchestration worker-start --environment local --agent <worker-agent> --spec-file <spec-path> --worktree new-child` with a spec pointing to the brief path and [builder skill](../builder/SKILL.md). On the first worker record `crew plans run <plan.md> <run-id>` and reuse that Run with `--run`. Order work by dependencies. Parallelize only approved independent work. Recheck early results if inputs change.
3. Run `crew plans item <plan.md> <n> <not started|under way|done> [note]` at changes, handback and push. Read each diff. Link reports and commits and record the disposition of each suggestion. Follow [handback](../builder/orca.md#workspaces). If the plan was wrong, correct it, renew affected approvals, recut briefs and leave the child's workspace before returning the item to its builder.
4. Whenever blocked run `crew plans wait <plan.md> "<who or what>: <what for>"` and `crew plans go <plan.md>` when it moves again. Keep existing [local pages](page.md) current. Progress alone never triggers publication.
5. [Ship and close](closing.md) unasked. Every plan requires independent review of the combined diff before push.
