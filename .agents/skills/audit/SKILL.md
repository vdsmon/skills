---
name: audit
description: Audit the architecture and maintainability of a repository, subsystem or refactor. Use when asked to find structural problems, assess what to clean up or produce a prioritized backlog of fixes. Read-only.
---

# Audit

**Scope** $ARGUMENTS

Default to the current repository. Follow a named concern across its callers, even if it spans several directories. For a single change, suggest [/pyramid](../pyramid/SKILL.md) when the question is what could be enforced earlier.

Keep the project untouched. Write reports and probes in fresh scratch outside the checkout. Never run project code in place, change shared state, publish or spend. Reproduce failures only in an isolated offline copy with safe inputs. These limits apply to every participant.

## Establish coverage

Read the working guide and record the root, scope, exclusions and, where available, branch, revision and dirty state. Audit the working files unless asked for a specific revision. Distinguish uncommitted work from committed behavior. A clean copy of HEAD omits local edits.

Start with the [file map](scan.md). Locate entry points, tests, generated or vendored trees and actual build and CI commands. Check what they include. If the scanner is unavailable, map the files directly and state the gap. A file count describes coverage, never quality.

## Trace failures

Follow one real path from input through the owning component to its consumer. Then check each boundary in scope from both sides.

- **Behavior.** Find an input, interrupted step or ordinary edit that produces a wrong result. Check it against the contract, current callers, tests and saved evidence. Verify that any receipt or replay describes the delivered result.
- **Design.** Find the hidden rule a caller has to remember. Use the [pyramid](../pyramid/SKILL.md) to choose the smallest change that prevents the failure. Check for the same cause elsewhere and whether an existing guard can own it.

Work solo when practical. If independent reads help and delegation is authorized, use [coordination](../coordination/SKILL.md). Split by subsystem or by the two questions above. Share the same snapshot, map and restrictions. Reconcile disputed claims, check shared boundaries yourself and cover missing slices or mark them unverified.

## Hand off

Lead with the most consequential finding, or say there is nothing to fix. Save a backlog grouped by root cause and ordered by impact and dependencies. For each independent commit give the failure, evidence at `file:line`, affected callers, proposed change and a test that distinguishes the bad behavior from the fix. Separate observed failures from those derived by reading. Cite both sides of a docs mismatch and flag unresolved product intent.

Report what ran, what you deliberately left alone and why, and what remains unverified. Give the report path and the first change worth making. Stop there. Implement fixes on request. [/prune](../prune/SKILL.md) is a separate, explicit request to remove proven leftovers.
