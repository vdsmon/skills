#!/usr/bin/env python3
"""Poll Codex usage and print a line only when it matters: the first reading, at or below --alert percent left (and at
each further drop), when the limit is reached, when a reset is detected, when reads keep failing, and around an
automatic reset. Every line starts with "codex-usage:".

The automatic reset is off unless --auto-reset is given. With it, the watcher calls codex_reset.py (which holds every
guard: lock, 6 h lockout, weekly cap, fresh reading, ledger, idempotency key) only after two readings in a row at or
below --reset-at percent. --stop-file PATH is written once when usage is at or below --alert and no automatic reset
will come, so a long-running loop can stop starting new work. State lives in the state folder, so a relaunched
watcher repeats nothing."""
import argparse, json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from codex_usage import STATE_DIR, lowest, read, summary, window_label
from codex_reset import LOCKOUT_H, WEEK, load_ledger, locked_until, resets_since, stamp

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = STATE_DIR / "state.json"


def parse(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--alert", type=float, default=3, help="print LOW at or below this percent left (default 3)")
    ap.add_argument("--auto-reset", action="store_true", help="allow one guarded reset at --reset-at (default off)")
    ap.add_argument("--reset-at", type=float, default=1, help="percent left that triggers the reset (default 1)")
    ap.add_argument("--max-per-week", type=int, default=1, help="resets allowed in the last 7 days (default 1)")
    ap.add_argument("--stop-file", help="file to write when low and no automatic reset will come")
    ap.add_argument("--interval", type=int, default=60, help="seconds between readings (default 60)")
    return ap.parse_args(argv)


def burn(history):
    recent = [h for h in history if h[0] > time.time() - 3600]
    if len(recent) < 2 or recent[-1][0] - recent[0][0] < 600:
        return None
    return round((recent[0][1] - recent[-1][1]) * 3600 / (recent[-1][0] - recent[0][0]), 1)


def why_no_reset(args, s, ledger, now):
    """None when an automatic reset may run now, else the reason it will not."""
    if not args.auto_reset:
        return "auto reset is off"
    if not s["resetCredits"]:
        return "no reset credits"
    done = resets_since(ledger, now - WEEK)
    if done >= args.max_per_week:
        return f"weekly cap reached ({done} reset(s) in 7 days, cap {args.max_per_week})"
    if now < locked_until(ledger):
        return f"locked until {stamp(locked_until(ledger))} after an attempt (lockout {LOCKOUT_H} h)"
    return None


def tick(state, s, args, now, reset, ledger):
    """One reading in, the lines to print out. `reset` runs codex_reset.py and returns its output."""
    msgs = []
    if "error" in s:
        state["fails"] = state.get("fails", 0) + 1
        if state["fails"] in (3, 15, 60):
            msgs.append(f"codex-usage: read failed {state['fails']} times in a row ({s['error'][:120]})")
        return msgs
    state["fails"] = 0
    name, w, win, reached = lowest(s)
    left, last = win["left"], state.get("last_left")
    state["history"] = [h for h in state.get("history", []) if h[0] > now - 7200] + [[now, left]]
    rate = burn(state["history"])
    where = (f"{name} {window_label(win['mins'])} window, resets {win['resets']}; {s['resetCredits'] or 0} reset credits"
             + (f"; burn {rate}%/h" if rate is not None else ""))
    blocked = why_no_reset(args, s, ledger, now)
    if state.get("alerted_at") == "reached" and not reached and s["ordinaryUsageAllowed"] is not False:
        state["alerted_at"] = None
    if last is None and left > args.alert:
        state["alerted_at"] = state["told_blocked"] = None  # a reset may have happened while nobody watched
    if last is None:
        msgs.append(f"codex-usage: watching, {left}% left; {where}; "
                    + ("auto reset on" if args.auto_reset else "auto reset off") + (f" ({blocked})" if args.auto_reset and blocked else ""))
    elif left > last + 10:
        msgs.append(f"codex-usage: reset detected, now {left}% left")
        state["alerted_at"] = state["told_blocked"] = None
        state["history"] = [[now, left]]
    if reached or s["ordinaryUsageAllowed"] is False:
        if state.get("alerted_at") != "reached":
            msgs.append(f"codex-usage: LIMIT REACHED ({reached or 'ordinary usage not allowed'}); {where}")
            state["alerted_at"] = "reached"
    elif left <= args.alert and (state.get("alerted_at") is None
                                 or (isinstance(state["alerted_at"], (int, float)) and left < state["alerted_at"])):
        msgs.append(f"codex-usage: LOW, {left}% left; {where}")
        state["alerted_at"] = left
    if left <= args.reset_at and last is not None and last <= args.reset_at:
        if blocked is None:
            try:
                out = reset()
            except subprocess.TimeoutExpired:
                out = f"timed out; the ledger holds the attempt, so no other reset for {LOCKOUT_H} h"
            msgs.append(f"codex-usage: AUTO RESET at {left}% left: {out[:400]}")
        elif args.auto_reset and state.get("told_blocked") != blocked:
            msgs.append(f"codex-usage: {left}% left, no automatic reset: {blocked}")
            state["told_blocked"] = blocked
    if args.stop_file and left <= args.alert and blocked is not None and not os.path.exists(args.stop_file):
        with open(args.stop_file, "w") as f:
            f.write(f"written by codex-usage at {stamp(now)}: {left}% left, no automatic reset ({blocked})\n")
        msgs.append(f"codex-usage: STOP file written ({args.stop_file}): {left}% left, {blocked}")
    state["last_left"] = left
    return msgs


def main():
    args = parse()
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    state["last_left"] = None  # a fresh watcher always prints its first reading

    def reset():
        cmd = [sys.executable, os.path.join(HERE, "codex_reset.py"), "--max-left", str(args.reset_at),
               "--max-per-week", str(args.max_per_week)]
        return subprocess.run(cmd, capture_output=True, text=True, timeout=600).stdout.strip()

    while True:
        for line in tick(state, summary(read()), args, time.time(), reset, load_ledger()):
            print(line, flush=True)
        STATE.write_text(json.dumps(state))
        time.sleep(args.interval)


if __name__ == "__main__":
    main()
