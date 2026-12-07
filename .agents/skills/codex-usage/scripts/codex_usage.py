#!/usr/bin/env python3
"""Read the ChatGPT subscription's Codex usage through `codex app-server` (account/rateLimits/read). The read costs no
usage. Prints one JSON line, or one sentence with --text: percent left per window, when each window resets, and the
reset credits. Never prints tokens, account ids or credit ids."""
import json, os, pathlib, queue, subprocess, sys, threading, time

STATE_DIR = pathlib.Path(os.environ.get("CODEX_USAGE_STATE", "~/.local/state/codex-usage")).expanduser()


def call(method, params, timeout=60):
    """One JSON-RPC request to a fresh `codex app-server` over stdio; returns its answer, or None after `timeout`
    seconds (a reader thread, so a silent server cannot hang the caller)."""
    p = subprocess.Popen(["codex", "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True)
    lines = queue.Queue()
    threading.Thread(target=lambda: [lines.put(l) for l in p.stdout], daemon=True).start()

    def send(msg):
        p.stdin.write(json.dumps(msg) + "\n"); p.stdin.flush()
    try:
        send({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "codex-usage", "version": "1.0"}}})
        send({"method": "initialized"})
        send({"id": 2, "method": method, "params": params})
        end = time.time() + timeout
        while time.time() < end:
            try:
                msg = json.loads(lines.get(timeout=max(0.1, end - time.time())))
            except (queue.Empty, ValueError):
                continue
            if msg.get("id") == 2:
                return msg
    finally:
        p.kill()
    return None


def read(timeout=40):
    return call("account/rateLimits/read", None, timeout)


def summary(msg):
    if not msg or "result" not in msg:
        return {"error": (msg or {}).get("error", {}).get("message", "no answer") if msg else "no answer"}
    r = msg["result"]
    buckets = r.get("rateLimitsByLimitId") or {"codex": r["rateLimits"]}
    out = {"ordinaryUsageAllowed": r.get("ordinaryUsageAllowed"),
           "resetCredits": (r.get("rateLimitResetCredits") or {}).get("availableCount"), "buckets": {}}
    for name, snap in buckets.items():
        b = {"plan": snap.get("planType"), "reached": snap.get("rateLimitReachedType")}
        for w in ("primary", "secondary"):
            win = snap.get(w)
            if win:
                b[w] = {"left": 100 - win["usedPercent"], "mins": win.get("windowDurationMins"),
                        "resets": time.strftime("%d/%m %H:%M", time.localtime(win["resetsAt"])) if win.get("resetsAt") else None}
        out["buckets"][name] = b
    return out


def lowest(s):
    """The window with the least left, as (bucket, window name, window, reached)."""
    wins = [(n, k, w, b.get("reached")) for n, b in s["buckets"].items() for k, w in b.items() if k in ("primary", "secondary")]
    return min(wins, key=lambda x: x[2]["left"])


def window_label(mins):
    return {300: "5 h", 10080: "weekly"}.get(mins, f"{mins} min")


def text(s):
    if "error" in s:
        return f"Codex usage unavailable: {s['error']}"
    parts = [f"{name} {window_label(w['mins'])} window: {w['left']}% left, resets {w['resets']}"
             for name, b in s["buckets"].items() for k, w in b.items() if k in ("primary", "secondary")]
    if s["ordinaryUsageAllowed"] is False:
        parts.append("ordinary usage is not allowed right now")
    return "; ".join(parts) + f"; {s['resetCredits'] or 0} reset credits"


if __name__ == "__main__":
    s = summary(read())
    print(text(s) if "--text" in sys.argv[1:] else json.dumps(s))
    sys.exit(1 if "error" in s else 0)
