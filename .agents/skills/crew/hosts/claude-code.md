# Claude Code host

What a new or resumed session has to know about itself:

- **After a compaction**, a SessionStart hook restores the role. If the restored text looks incomplete, re-read the role file whole before acting.
- **In a fork**, the session ID is new and no role follows. The same hook says so at the start and when to set it again.

A background command wakes this session when it ends, so use one for a plain wait such as `gh pr checks <n> --watch` and end your turn. Claude Code kills it after 30 minutes, or at the `timeout` you set, two hours at most. Monitor, for when each event matters, gets 30 minutes at most.

Both may only [watch](../orca.md#operational-helpers) a job that could outlast them. Start the job detached and record its folder (macOS has no `setsid`, and `nohup` dies with the command):

```sh
job=$(mktemp -d); echo "$job"
perl -MPOSIX -e 'fork and exit; setsid; exec @ARGV' sh -c 'echo $$ >"$0/pid"; "$@"; echo $? >"$0/status"' "$job" <command> >"$job/log" 2>&1 </dev/null
```

Then watch it in the background: `while kill -0 "$(cat <folder>/pid)" 2>/dev/null; do sleep 30; done; cat <folder>/status`. If the watch ends first, check the log for progress and start another. A finished job without a status was killed.
