---
name: codex-usage
description: Checks and watches the user's Codex usage on the ChatGPT subscription (percent left per window, resets, reset credits), warns before it runs out and can spend one guarded reset. Use when asked about Codex quota, limits or resets, or before Codex-heavy work.
when_to_use: The user asks how much Codex is left, about Codex quota, limits, rate limits or reset credits, wants to be warned when Codex runs low, wants an automatic reset, or is about to launch Codex-heavy work (codex exec runs, Sol, Luna or Astra consults, overnight loops), even without saying "usage". Not for Claude Code or Anthropic API usage.
allowed-tools: Bash(python3 *codex-usage/scripts/codex_usage.py*) Bash(python3 *codex-usage/scripts/codex_reset.py*--dry-run*) Bash(python3 *codex-usage/scripts/watch.py*)
---

# Codex usage

The scripts sit in `scripts/` beside this file; below, `<skill-base-dir>` is this skill's base directory. They talk to the local `codex` CLI through `codex app-server`. Reading usage costs no usage and needs no API key; it uses the ChatGPT login the CLI already has. Nothing they print contains a token, an account id or a credit id.

## Check now

```bash
python3 "<skill-base-dir>/scripts/codex_usage.py" --text
```

It prints one sentence per window: percent left and when the window resets, plus the reset credits. Without `--text`, it prints JSON. Answer with the lowest window first: that is the one that will stop work. Exit code 1 means the read failed. The usual cause is that `codex` is not logged in or not installed; say so, and do not guess a number.

## Watch

`watch.py` reads usage every minute and prints a line, starting with `codex-usage:`, only when something matters:
- the first reading;
- LOW, at or below `--alert` percent and at each further drop;
- LIMIT REACHED;
- a reset detected;
- repeated read failures;
- an automatic reset;
- the stop file.

In Claude Code, run the watch command under Monitor with its longest timeout (30 minutes) and rearm it when it expires. When a LOW, LIMIT REACHED or AUTO RESET line arrives and the user may be away, send a PushNotification.

On other agents, use the orchestration skill to dispatch a small Orca worker in the current workspace. Give it the resolved path to `watch.py` and the requested options. Have it run the watch and return the LOW, LIMIT REACHED or AUTO RESET lines from the next alert with `worker_done`. End your turn after dispatch. When Orca wakes you, relay the alert and rearm the watch if the user asked for continued monitoring.

```bash
python3 "<skill-base-dir>/scripts/watch.py" --alert 3
```

| Option | Default | Meaning |
|---|---|---|
| `--alert N` | 3 | print LOW at or below N% left |
| `--auto-reset` | off | allow a guarded reset |
| `--reset-at N` | 1 | reset only after two readings in a row at or below N% |
| `--max-per-week N` | 1 | resets allowed in the last 7 days, counted from the ledger |
| `--stop-file PATH` | none | written once when usage is at or below `--alert` and no automatic reset will come, so a loop can stop starting new work |
| `--interval S` | 60 | seconds between readings |

## Resets: a spent credit never comes back

A reset credit brings the window back to 100%, but once spent it is gone. So:
- Turn on `--auto-reset` only when the user asked for an automatic reset in this conversation. A request from an earlier conversation does not count.
- Raise `--max-per-week` only when the user names the number. For example, "one more reset this week, there was one on Monday" means `--max-per-week 2`.
- For a manual reset, run `codex_reset.py --dry-run` first and show the user what it would do. Run it without `--dry-run` only after the user says yes.

`codex_reset.py` holds every guard, so a watcher, a manual call and a second session cannot spend two credits by mistake:
- an exclusive lock;
- a 6 h lockout after any attempt, whatever its outcome;
- the weekly cap;
- a fresh reading that must show at most `--max-left` percent left (default 1) and an available credit;
- a ledger entry written before the call, with an idempotency key.

Credits expire. `codex_reset.py --expiring-within M` spends the credit that expires first only when it expires within M minutes, at any usage below 100% (or `--max-left`). That credit is lost anyway, so the reset is marked `expiring` in the ledger and does not count toward the weekly cap; the lock, the lockout and the ledger still apply. `spend_expiring.py` reads when the credits expire and, when the first one expires within the next 30 minutes, sleeps until 2 minutes before and runs that reset. The LaunchAgent `com.victordsm.codex-expiring-reset` starts it every 30 minutes and logs to `expiring-reset.log` in the state folder.

Exit codes: 0 consumed (or would, with `--dry-run`), 3 locked out, 4 not low enough or no credit, 5 the call failed, 6 weekly cap reached.

## State

`~/.local/state/codex-usage/` holds `ledger.json` (every reset attempt: when, outcome, percent left and credits before and after), `ledger.lock` and `state.json` (the watcher's memory). The ledger is the only record of past resets, so never delete or edit it. Set `CODEX_USAGE_STATE` to another folder only for tests.
