# Workers

Follow [worker guidance](../builder/orca.md) and use only the brief for this job. Check current subscription limits before assigning work. Recheck stale data, never launch a model to test availability and return new work to a recovered primary without interrupting healthy workers.

Parallelize independent reads when authorized. Isolate competing arms in separate runs with private outputs and separate children for independent writes. [Plan cleanup](../builder/orca.md#workspaces) before creating either a checkout or project. Record model, effort, cost, stop, dispatch and wake. Verify returned artifacts and costs. Review shared code with `crew review diff` on the combined change.

## Briefs

Send the relevant brief by path. Specify one observable outcome, inputs and boundaries. Keep predictions private. Adapt the closest brief for other jobs.

End every brief with this block.

```
Use Orca ask for questions and worker_done for your report. Follow the builder orca.md caller identity rules. Report milestones and waits before long runs. Push nothing. End each commit with "Agent: <agent>".
```

### An arm

```
Build and run <one change> for <question> in <workspace and branch>. Leave other arms, measurement and interpretation to the lead.
Run <steps> on <inputs> at <measured cost> per run. Ask before exceeding <cap>. Record failures and timeouts without retries.
In <output folder>, save raw outputs and rows.tsv with date, mode, arm, input, run_id, score, cost, status, note for each run. Report commits, judgment calls, anomalies and missing evidence.
```

### An analyst

```
Read only <comparison.md> and <raw sources>. Write only in <output folder>. Independently recompute paired differences on the reserved inputs with your own code. Use inputs as units and repeats for noise.
Report all counts, exclusions and reasons, the estimate and its exact or Bayesian interval. Compare the planned gain and sample size with repeat noise from <source or unknown>. Identify blind spots. If inconclusive, say what would resolve it.
```

### The adversary

```
Challenge <claim with counts> against <raw outputs> and <producing code>. Check for leaks, selection bias, bugs, noise and competing explanations. Report up to three concrete alternatives, likeliest first, with evidence and a cheap distinguishing test. If none, report what you checked. Write only in <output folder>.
```

### A method read

```
Review <card> and <comparison.md> before execution. Verify measurement claims against saved runs. Check decision relevance, sample size, noise, development leakage, confounded arms, movable thresholds, rival explanations and cheaper tests.
For each objection show the scenario and wrong inference. Mark it BLOCKER if the result would be uninterpretable, otherwise NOTE. Lead with whether anything blocks the run. Skip style. Maximum 400 words. Change no files.
```
