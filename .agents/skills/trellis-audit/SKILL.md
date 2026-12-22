---
name: trellis-audit
description: Audit a directory or repository for structural and architectural failures using the Trellis inverted pyramid. Use for an evidence-backed audit backlog, including audits of a refactor, subsystem or whole project.
---

Deliver a backlog of independently committable fixes. Keep tracked files read-only. Write reports and probe fixtures in a fresh scratch folder outside every disposable worktree. Prefer external scratch. For scratch inside the caller's repository, verify Git ignores it and exclude it from the scan. Never commit, push, open a PR, call paid or external APIs, or run a target command that could do any of those things. These limits apply to every worker.

Weigh the Trellis layers in order. **Codebase and architecture** shape the next change an engineer or agent will copy. **Static analysis and tests** enforce the boundary. **Verification artifacts** let another reader establish what actually happened, such as a replay or receipt tied to the delivered bytes. **Thin prose** holds the judgment that remains. Trace a concrete failure through these layers and propose the smallest design that prevents it.

## 1. Measure before dispatch

Record the repo, target, current branch, HEAD and working-tree status in scratch. Read the target's working guide. Find its corresponding tests, external callers, generated trees and vendored copies. Record exclusions and why they apply. Run the scanner with Python 3.11+ before starting any worker. Resolve `<skill-base-dir>` from this skill's own location.

```sh
python3 "<skill-base-dir>/scripts/trellis_scan.py" --repo "<repo>" --target "<target>" --json-out "<scratch>/scan.json" --md-out "<scratch>/scan.md"
```

Pass `--tests` and repeat `--extra-scan` for callers outside the target. Input directories and exclusion globs are repo-relative. Use `--exclude` for known out-of-scope trees, `--env-prefix` for undeclared namespaces, `--legacy-pattern` for project-specific retired names and `--max-lines` for the project's ceiling (comparison default 600). Give workers the map and exact evidence paths. Reuse its counts. For other languages, inventory their source and native gates separately before sizing.

Interpret the map within its scope. Cycles are groups of explicitly imported modules. Reachability starts at `steps/` and `entrypoints/` and includes deferred edges. Check registries and dynamic loaders before declaring a module unused. The env scan infers namespaces from the first underscore and sees literal names. Backtick candidates require a directory anchor in the checkout. Strict ty measures matching overrides with error rules. Read the actual CI command and exclusions before calling a rule enforced.

## 2. Choose the audit

Resolve current model IDs with `crew model gpt astra`, `crew model gpt sol` and `crew model claude opus`, and put them where the commands below say so. Use the installed Orca `orchestration` guide for local dispatch, parallel starts, reactive wakes and worker release. Put the revision, owned scope, caller boundaries, scratch output path, read-only rules and evidence standard in each brief. Each worker owns a distinct report. End the turn after dispatch. Resume on a worker question, failure or handback, never by polling, sleeping or running a watcher.

**Focused dual lens.** Use for one subsystem around 25k LOC or less, or around 120 Python files or fewer when LOC is unavailable. Count extensionless tools in the LOC budget. Dispatch two independent readers together using `orca orchestration worker-start --worktree current --environment local`.

- **Mechanical and offline-probe auditor** (`--agent codex --model <gpt astra ID> --effort high`). Verify scanner candidates against callers and existing tests. Trace configuration, seams, cache keys, accounting and edge cases. Exercise minimal inputs offline, in memory. Identify tests with duplicate failure coverage and dead parameters or branches. Group occurrences that one commit can fix.
- **Architecture, mental-model and enforceability critic** (`--agent claude --model <claude opus ID> --effort high`). Start from the map and read selected facades and consumers. Apply the useEffect test: which ordinary-looking call requires hidden knowledge to use correctly? Trace prose doing code's job, mutable phase transitions and missing Layer 3 evidence. Name a fitting rule in `test_invariants.py` or its local equivalent. Include a “Trade-offs — leave alone” section with evidence.

**Map-reduce.** Use for whole-project requests, multiple subsystems or a target above roughly 25k LOC. Audit the caller's recorded HEAD. Identify local edits separately. If the requested scope includes uncommitted content, audit that content in the caller's workspace and identify it explicitly in the report. A child checkout contains only the committed snapshot.

1. Start the Master Auditor with `orca orchestration worker-start --environment local --worktree new-child --base-branch <current-branch> --name <unique-name> --display-name "<project> Trellis audit" --comment "<scope and revision>" --setup skip --agent codex --model <gpt astra ID> --effort high --spec-file <brief>`. Record its child selector and branch from the receipt. For a detached HEAD, pass the recorded commit as the base ref. The master verifies its HEAD matches the recorded commit before scanning.
2. The master scans each subsystem into scratch and assigns every source, test, tool, doc and configuration boundary to one slice. Aim for 10–15k LOC per slice. Name the producer and consumer at each seam. Create its own Run with `orca orchestration run-create --environment local --objective "<audit and revision>"`. Give each slice its scan and use `worker-start --environment local --worktree current --run <run> --agent codex --model <gpt sol ID> --effort medium` with its own spec. Start up to four at once per wave. Use reactive wakes at both levels.
3. Read every returned report and cross-check both ends of shared contracts. Recover missing slices through Orca or audit them directly. Mark the result partial if a scope remains blocked. Reproduce disputed outcomes with safe offline probes. Reduce repeated causes into one fix. Build the per-subsystem Trellis maturity scorecard and write the unified backlog in scratch. On an active refactor branch, an optional Opus critic can synthesize the scorecard and key cross-boundary facades using the focused critic's settings.
4. Verify the unified backlog, scan pairs and slice evidence are readable outside the child. Check all dispatches have settled, release their workers, and confirm the child still points at the recorded SHA and is clean including untracked files. From its parent run `orca worktree rm --worktree <child-selector> --delete-branch` and verify both child and branch are gone. Preserve and report any unexpected work.

## 3. Hand off the backlog

Lead with the decision the evidence calls for. Give each subsystem a scorecard row with files/LOC, largest module and LOC, extensionless tool count/LOC, modules/tools over ceiling, strict typing numerator/denominator and percentage, lint suppressions, enforced invariants with test locations, and principal risk. Distinguish a measured threshold from an enforced gate. State snapshot, coverage, scanner limits, and which checks actually ran. A deferred import cycle, a lexical match or missing evidence alone cannot establish a runtime failure.

Group items into dependency-ordered waves. Give each one an ID, priority, timing, owner, dependencies and exact repo-relative `file:line` scope. Describe the input or ordinary agent edit, the wrong outcome, the minimal from-scratch fix across all affected callers, and the deterministic invariant or test that fails before and passes after. Each item must stand alone as one commit. Merge duplicates by cause and acceptance test. Report doc-versus-code inconsistencies with both locations. Flag unresolved product intent for its owner.

- **P0** Data loss, a silent wrong decision, or a billing or security footgun.
- **P1** A broken gate, isolation or ownership boundary, or missing verification artifact.
- **P2** Strictness, clarity, duplication or API friction with a concrete consequence.
- **P3** Narrow cleanup or documentation drift.

Include **Checked & intentionally left alone** with verified-clean areas, trade-offs and the evidence for keeping them. Name unverified areas separately. Close with the backlog's absolute path and an explicit handoff, such as “Give wave 1 and its acceptance tests to /architect, in dependency order.” Implementation starts with a separate request.
