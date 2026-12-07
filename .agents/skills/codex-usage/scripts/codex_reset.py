#!/usr/bin/env python3
"""Consume ONE Codex rate-limit reset credit (the available one that expires first) through `codex app-server`
(account/rateLimitResetCredit/consume). A spent credit cannot come back, so every guard runs before the call:

1. One process at a time: an exclusive lock on ledger.lock for the whole run.
2. A 6 h lockout after any attempt, whatever its outcome (reset, error, timeout, or a process killed mid-call).
   No usage reading lags that long.
3. A weekly cap: at most --max-per-week resets (default 1) in the last 7 days, counted from the ledger.
4. A fresh reading must show at most --max-left percent left (default 1) and an available credit.
5. The attempt goes into the ledger BEFORE the call, with an idempotency key, so the backend refuses a duplicate.
6. After the call it reads usage again and records the percent left and the credits, before and after.

--expiring-within M spends a credit only when the one that expires first expires within M minutes, at any percent left
below 100 unless --max-left is given: that credit is lost anyway, so such a reset is marked "expiring" in the ledger and
does not count toward the weekly cap.

--dry-run runs every guard and says what it would do; it never calls consume and never writes the ledger.
Exit codes: 0 consumed (or would, with --dry-run), 3 locked out, 4 not low enough or no credit, 5 the call failed or
gave another outcome, 6 weekly cap reached. Never prints tokens or credit ids."""
import argparse, fcntl, json, os, sys, time, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from codex_usage import STATE_DIR, call, read, summary

LEDGER, LOCK = STATE_DIR / "ledger.json", STATE_DIR / "ledger.lock"
LOCKOUT_H = 6
WEEK = 7 * 24 * 3600


def load_ledger():
    return json.loads(LEDGER.read_text()) if LEDGER.exists() else []


def resets_since(ledger, t):
    return sum(e.get("outcome") == "reset" and not e.get("expiring") and e["at"] >= t for e in ledger)


def locked_until(ledger):
    return ledger[-1]["at"] + LOCKOUT_H * 3600 if ledger else 0


def save(ledger):
    tmp = LEDGER.with_suffix(".tmp")
    with open(tmp, "w") as f:
        json.dump(ledger, f, indent=1)
        f.flush(); os.fsync(f.fileno())
    os.replace(tmp, LEDGER)


def left_and_credits():
    m = read()
    s = summary(m)
    if "error" in s:
        return None, None, None
    left = min(w["left"] for b in s["buckets"].values() for k, w in b.items() if k in ("primary", "secondary"))
    credits = [c for c in (m["result"].get("rateLimitResetCredits") or {}).get("credits") or [] if c["status"] == "available"]
    return left, s["resetCredits"], credits


def stamp(t):
    return time.strftime("%d/%m %H:%M", time.localtime(t))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--max-left", type=float, help="consume only at or below this percent left (default 1, or 99 with "
                                                    "--expiring-within)")
    ap.add_argument("--max-per-week", type=int, default=1, help="resets allowed in the last 7 days (default 1)")
    ap.add_argument("--expiring-within", type=float, metavar="M",
                    help="consume only the credit that expires within M minutes; exempt from the weekly cap")
    ap.add_argument("--dry-run", action="store_true", help="run every guard, consume nothing, write nothing")
    args = ap.parse_args()
    expiring = args.expiring_within is not None
    if args.max_left is None:
        args.max_left = 99 if expiring else 1
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    with open(LOCK, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        ledger = load_ledger()
        now = time.time()
        if now < locked_until(ledger):
            last = ledger[-1]
            print(json.dumps({"refused": f"locked out until {stamp(locked_until(ledger))}: an attempt at {stamp(last['at'])} "
                                         f"(outcome {last['outcome']})"}))
            return 3
        done = resets_since(ledger, now - WEEK)
        if not expiring and done >= args.max_per_week:
            print(json.dumps({"refused": f"weekly cap: {done} reset(s) in the last 7 days, cap {args.max_per_week}"}))
            return 6
        left, count, credits = left_and_credits()
        if left is None or left > args.max_left or not count or not credits:
            print(json.dumps({"refused": f"not needed or not possible: {left}% left (max {args.max_left}), {count} credits"}))
            return 4
        first = min(credits, key=lambda c: c.get("expiresAt") or 2**62)
        expires = stamp(first["expiresAt"]) if first.get("expiresAt") else None
        if expiring and not (first.get("expiresAt") and first["expiresAt"] <= now + args.expiring_within * 60):
            print(json.dumps({"refused": f"no credit expires within {args.expiring_within:g} min: the first expires {expires}"}))
            return 4
        if args.dry_run:
            print(json.dumps({"dry_run": f"would consume the credit that expires {expires}: {left}% left, {count} credits"}))
            return 0
        entry = {"at": now, "key": str(uuid.uuid4()), "outcome": "pending", "left_before": left, "credits_before": count,
                 "credit_expires": expires, **({"expiring": True} if expiring else {})}
        ledger.append(entry)
        save(ledger)
        answer = call("account/rateLimitResetCredit/consume", {"idempotencyKey": entry["key"], "creditId": first["id"]})
        entry["outcome"] = ((answer or {}).get("result") or {}).get("outcome") or \
            "error: " + str(((answer or {}).get("error") or {}).get("message", "no answer"))[:200]
        save(ledger)
        time.sleep(5)
        entry["left_after"], entry["credits_after"], _ = left_and_credits()
        save(ledger)
        print(json.dumps({k: v for k, v in entry.items() if k != "key"}))
        return 0 if entry["outcome"] == "reset" else 5


if __name__ == "__main__":
    sys.exit(main())
