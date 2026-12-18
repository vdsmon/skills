# Lab workers

Use the shared [Orca guide](../builder/orca.md) for caller identity, subscription usage, fallback, dispatch and cleanup. The lead chooses the family, model, reasoning effort and concurrency. Match them to the cost of being wrong, observed capability, uncertainty and remaining allowance. Respect writer and delegation limits.

Parallelize independent reads where useful. Isolate competing arms in separate runs with private outputs and separate children for independent writes. Record actual model, effort, cost, stop, dispatch and wake. Verify returned artifacts and spend. Review shared code with `crew review diff` on the combined change.

## Independent reads

A disposable probe can use a direct deterministic check. For a consequential decision get independent verification, typically one blind analysis for an auditable comparison and two independent analyses from different non-author families for high stakes or noisy judgment. Increase scrutiny when errors could survive the first check. Honor any stricter project minimum. Keep the pre-run method gate separate from result verification.

Prepare a neutral comparison with the original goal, rules and floors. Supply one self-contained evidence file with raw observations for a method read or raw outputs and all attempt statuses for analysis. Include only authorized data. Omit predictions, the notebook, arguments and other readers' conclusions. The snapshot is a reading boundary enforced by the brief, not a sandbox.

```bash
crew review method --wrote <agent> <comparison.md> <evidence-file>
crew review analysis --wrote <agent> <comparison.md> <evidence-file>
```

Repeat `--wrote` for every family that designed or wrote the material, including the candidate and method. For a second independent analysis use a fresh snapshot of the same inputs and `--exclude <first-reader-family>`, from the first folder's `reader`. Follow [collection and fallback](../builder/orca.md#independent-review). Never count a follow-up as an independent check. If no eligible family remains, hold the decision and take it to Victor.

## Briefs

Send only the brief for this job, by path. Adapt the examples and specify one observable outcome, inputs and boundaries. Include delivery instructions for ordinary workers.

```
Use Orca ask for questions and worker_done for your report. Follow the dispatch's caller identity rules. Report milestones and waits before long runs. Push nothing. End each commit with "Agent: <agent>".
```

### An arm

```
Build and run <one change> for <question> in <workspace and branch>. Leave other arms, measurement and interpretation to the lead.
Run <steps> on <inputs> at <measured cost> per run. Ask before exceeding <cap>. Record failures and timeouts without retries.
In <output folder>, save raw outputs and rows.tsv with date, mode, arm, input, run_id, score, cost, status, note for each run. Report commits, judgment calls, anomalies and missing evidence.
```

### The adversary

Use a separate challenge when it could expose an overlooked explanation. Keep it separate from blind analysis.

```
Challenge <claim with counts> against <raw outputs> and <producing code>. Check for leaks, selection bias, bugs, noise and competing explanations. Report concrete alternatives with evidence and a cheap distinguishing test. If none, report what you checked. Write only in <output folder>.
```
