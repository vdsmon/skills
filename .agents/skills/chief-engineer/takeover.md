# Take over a plan

Take over only on Victor's word. Read the plan, including its holder and Run. Record the old holder's family before changing it. Use `orca agent list --json` and `orca agent read <orca session id> --json` for decisions or worker replies missing from the record.

Keep the previous coordinator available until routing is verified. Closing its terminal can return an unanswered question to a builder. Run `crew plans hold <plan.md> --agent <agent>` and, for the recorded Run, `orca orchestration run-use --id <run>`. Verify the coordinator and live dispatches. If routing fails, preserve the old chat and resolve ownership before starting work. Reconcile prior actions, waits, permissions and remaining checks before resuming.

Pass `--wrote <agent>` for each previous author when reviewing a plan or grilling. Preserve commit trailers and identify uncredited diff writers too. Leave other plans and Runs alone.
