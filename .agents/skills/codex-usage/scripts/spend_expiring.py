#!/usr/bin/env python3
"""Spend a reset credit in its last minutes instead of letting it expire. Reads when the available credits expire; if
the first one expires within --horizon minutes, sleeps until --before minutes ahead of that and runs
`codex_reset.py --expiring-within <before + 1>`, which holds every guard. Meant to run every --horizon minutes from
launchd, so each credit is caught by exactly one run."""
import argparse, json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from codex_usage import read


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--before", type=float, default=2, help="minutes before expiry to spend the credit (default 2)")
    ap.add_argument("--horizon", type=float, default=30, help="look this many minutes ahead (default 30)")
    args = ap.parse_args()
    m = read()
    if not m or "result" not in m:
        print(json.dumps({"error": "usage read failed"})); return 1
    credits = [c for c in (m["result"].get("rateLimitResetCredits") or {}).get("credits") or []
               if c["status"] == "available" and c.get("expiresAt")]
    if not credits:
        return 0
    at = min(c["expiresAt"] for c in credits) - args.before * 60
    wait = at - time.time()
    if wait > args.horizon * 60:
        return 0
    if wait > 0:
        print(json.dumps({"waiting": f"spending the credit at {time.strftime('%d/%m %H:%M:%S', time.localtime(at))}"}), flush=True)
        time.sleep(wait)
    return subprocess.call([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "codex_reset.py"),
                            "--expiring-within", str(args.before + 1)])


if __name__ == "__main__":
    sys.exit(main())
