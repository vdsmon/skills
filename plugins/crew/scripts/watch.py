#!/usr/bin/env python3
"""Wakes a crew coordinator through Orca mail when something it waits on moves, for any agent.

  watch.py start --name <name> (--check <command> | --dispatch <id> | --pr <number>) [options]
  watch.py list
  watch.py stop <name>

start opens an Orca terminal titled "watch: <name>" that runs the loop (watch.py run <state>), so
Victor sees every watch and closing its tab stops it. The loop spends no model tokens. When it has
something to say, it sends the coordinator one handoff mail, which wakes an idle chat where status
mail does not (docs/experiments.md #77), and closes its terminal.

  --check <command>  a bash command run each tick: exit 0 wakes with its output; 1 keeps waiting;
                     any other code three ticks in a row wakes, since the check itself is broken.
  --dispatch <id>    an Orca worker: ends without mail when the worker settles, because Orca's own
                     mail reports that; wakes when it waits on a person or shows no progress.
  --pr <number>      a GitHub pull request: wakes when it merges or closes, or a check fails, and,
                     with --until checks, also when every check has finished.
  --stuck <time>     wake when the check's output, or the worker's activity, stays the same this
                     long (a --dispatch watch defaults to 30m).
  --for <time>       wake when this long passes with nothing else (default 24h).
  --every <time>     time between ticks (default 60s). Times are <n>s, <n>m or <n>h.
  --to <mailbox>     who wakes: by default this session, its chat id in a chat or its terminal
                     handle in a terminal.
  --repo <owner/name> the pull request's repository, when it is not the current directory's.

Exit 0 on success, 2 on a usage error, 4 when Orca or the state cannot be reached.
"""
import argparse
import json
import os
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

# Orca's mail type that wakes an idle chat; status mail never wakes.
WAKE_TYPE = "handoff"
# Worker states after which Orca has already told the coordinator, or will.
SETTLED = {"succeeded", "failed", "cancelled", "completed"}
GONE = {"exited", "lost"}
# A failing check, or Orca not answering, wakes only after this many ticks in a row: one blip is not news.
ERRORS_TO_WAKE = 3
# A mail that cannot be sent is retried each tick this many times, then the terminal stays open with why.
SEND_TRIES = 10
# A pull request may show no checks for a while after it opens; past this, "no checks" is the answer.
NO_CHECKS_GRACE = 300
# The run loop records its pid within a moment of start; a state file without one is live this long.
START_GRACE = 120
OUTPUT_TAIL = 30


def crew_home():
    return Path(os.environ.get("CREW_HOME") or str(Path.home() / ".agents" / ".crew")).expanduser()


def watches_dir():
    return crew_home() / "watches"


def orca_cli():
    return os.environ.get("ORCA_CLI_COMMAND") or "orca"


def seconds(text):
    m = re.fullmatch(r"(\d+)([smh])", text or "")
    if not m:
        raise argparse.ArgumentTypeError(f"'{text}' is not a time like 90s, 30m or 24h")
    return int(m.group(1)) * {"s": 1, "m": 60, "h": 3600}[m.group(2)]


def own_mailbox():
    """This session's Orca mailbox: a chat is addressed by its session id, a terminal by its handle."""
    if os.environ.get("ORCA_STRUCTURED_SESSION") == "1" and os.environ.get("ORCA_AGENT_SESSION_ID"):
        return f"orca_session_id:{os.environ['ORCA_AGENT_SESSION_ID']}"
    return os.environ.get("ORCA_TERMINAL_HANDLE") or None


def orca(*args, timeout=30):
    """An Orca CLI call's result, or None when Orca did not answer with one."""
    try:
        done = subprocess.run([orca_cli(), *args, "--json"], capture_output=True, text=True, timeout=timeout)
        reply = json.loads(done.stdout)
    except (OSError, subprocess.SubprocessError, ValueError):
        return None
    return reply.get("result") if isinstance(reply, dict) and reply.get("ok", True) else None


def alive(pid):
    try:
        os.kill(int(pid), 0)
    except (OSError, ValueError, TypeError):
        return False
    return True


def live(state):
    """A watch is live while its loop runs, or for a moment after start before the loop recorded itself."""
    if state.get("pid"):
        return alive(state["pid"])
    return time.time() - state.get("started", 0) < START_GRACE


def load(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def save(path, state):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=1)
    os.replace(tmp, path)


def live_watches():
    """Every live watch's state, for list and for the crew's Stop hook."""
    found = []
    for path in sorted(watches_dir().glob("*.json")):
        state = load(path)
        if isinstance(state, dict) and live(state):
            found.append(state)
    return found


def target_line(state):
    kind, target = state["kind"], state["target"]
    if kind == "check":
        return f"Check: {target}"
    if kind == "dispatch":
        return f"Worker: dispatch {target}"
    repo = f" in {state['repo']}" if state.get("repo") else ""
    return f"Pull request: #{target}{repo}"


# Each probe returns (event, detail, fingerprint): event is None to keep waiting, "quiet" to end without
# mail, "error" for a failed read, or the short news a wake carries; fingerprint is what progress changes.

def probe_check(state):
    try:
        done = subprocess.run(["bash", "-c", state["target"]], capture_output=True, text=True,
                              timeout=max(state["every"] * 2, 120))
    except subprocess.TimeoutExpired:
        return "error", "the check did not finish in time", None
    output = (done.stdout + done.stderr).strip()
    if done.returncode == 0:
        return "done", output, None
    if done.returncode == 1:
        return None, output, done.stdout
    return "error", f"exit {done.returncode}\n{output}", None


def probe_dispatch(state):
    show = orca("orchestration", "worker-show", "--dispatch", state["target"])
    if show is None:
        return "error", "Orca did not answer worker-show", None
    if show.get("state") in SETTLED or show.get("liveness") in GONE:
        return "quiet", "", None
    if show.get("waitingOnHuman") is True:
        return "waits on a person", f"stage: {show.get('stage')}", None
    read = orca("orchestration", "worker-read", "--dispatch", state["target"])
    if read is None:
        return "error", "Orca did not answer worker-read", None
    projection = read.get("projection") or {}
    stage = projection.get("stage") or {}
    messages = (read.get("transcript") or {}).get("messages") or []
    fingerprint = json.dumps([stage, (projection.get("evidence") or {}).get("lastObservedAt"),
                              len(messages), messages[-1].get("id") if messages else None], sort_keys=True)
    waiting = (stage.get("backgroundWait") or {}).get("commands")
    detail = f"stage: {stage.get('detail')}, activity: {stage.get('activity')}"
    if waiting:
        detail += f", waiting on: {'; '.join(map(str, waiting))}"
    return None, detail, fingerprint


def gh(state, *args):
    repo = ["--repo", state["repo"]] if state.get("repo") else []
    try:
        done = subprocess.run(["gh", *args, *repo], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    return done.stdout


def probe_pr(state):
    number = str(state["target"])
    view = gh(state, "pr", "view", number, "--json", "state,url")
    try:
        pr = json.loads(view or "")
    except ValueError:
        return "error", "gh could not read the pull request", None
    if pr.get("state") in ("MERGED", "CLOSED"):
        return pr["state"].lower(), pr.get("url", ""), None
    try:
        checks = json.loads(gh(state, "pr", "checks", number, "--json", "name,bucket") or "[]")
    except ValueError:
        checks = []
    failed = [c["name"] for c in checks if c.get("bucket") in ("fail", "cancel")]
    if failed:
        return "a check failed", ", ".join(failed), None
    if state.get("until") == "checks":
        if checks and all(c.get("bucket") in ("pass", "skipping") for c in checks):
            return "checks passed", ", ".join(c["name"] for c in checks), None
        if not checks and time.time() - state["started"] > NO_CHECKS_GRACE:
            return "no checks reported", "", None
    return None, "", None


PROBES = {"check": probe_check, "dispatch": probe_dispatch, "pr": probe_pr}


def mail(state, news, detail):
    body = [f'The watch "{state["name"]}" ended: {news}.', target_line(state)]
    tail = "\n".join(detail.splitlines()[-OUTPUT_TAIL:]) if detail else ""
    if tail:
        body += ["", "What it saw last:", "```", tail, "```"]
    body += ["", "This says what the watch saw, not why: look before acting. Arm a new watch to keep waiting."]
    fd, path = tempfile.mkstemp(prefix="crew-watch-", suffix=".md")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write("\n".join(body) + "\n")
    try:
        sent = orca("orchestration", "send", "--to", state["to"], "--type", WAKE_TYPE,
                    "--subject", f"watch {state['name']}: {news}", "--body-file", path)
    finally:
        os.unlink(path)
    return sent is not None


def close_own_terminal():
    handle = os.environ.get("ORCA_TERMINAL_HANDLE")
    if handle:
        orca("terminal", "close", "--terminal", handle)


def run(path):
    state = load(path)
    if not isinstance(state, dict):
        print(f"watch.py: cannot read {path}", file=sys.stderr)
        return 4
    state["pid"] = os.getpid()
    save(path, state)
    # A check runs where it was armed, wherever Orca opened the terminal.
    if os.path.isdir(state.get("cwd") or ""):
        os.chdir(state["cwd"])

    def stop(*_):
        Path(path).unlink(missing_ok=True)
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGHUP, stop)
    print(f"watch {state['name']}: {target_line(state)}; wakes {state['to']}", flush=True)

    probe, errors, tries = PROBES[state["kind"]], 0, 0
    last_print, changed_at = None, time.time()
    news = detail = None
    while True:
        if news is None:
            event, detail, fingerprint = probe(state)
            now = time.time()
            if event == "quiet":
                print(f"watch {state['name']}: the worker settled; Orca reports it", flush=True)
                break
            if event == "error":
                errors += 1
                if errors >= ERRORS_TO_WAKE:
                    news = "the check keeps failing" if state["kind"] == "check" else "it cannot read its target"
            elif event:
                news = event
            else:
                errors = 0
                if fingerprint is not None and fingerprint != last_print:
                    last_print, changed_at = fingerprint, now
                elif state.get("stuck") and now - changed_at >= state["stuck"]:
                    news = f"no progress for {state['stuck'] // 60} min"
            if news is None and now - state["started"] >= state["for"]:
                news = "its time ran out"
        if news is not None:
            tries += 1
            if mail(state, news, detail or ""):
                print(f"watch {state['name']}: woke {state['to']}: {news}", flush=True)
                break
            if tries >= SEND_TRIES:
                print(f"watch {state['name']}: could not send its mail ({news}); this terminal stays open",
                      file=sys.stderr, flush=True)
                Path(path).unlink(missing_ok=True)
                return 4
        time.sleep(state["every"])
    Path(path).unlink(missing_ok=True)
    close_own_terminal()
    return 0


def start(args):
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,60}", args.name):
        print("watch.py: a name is 1 to 60 letters, digits, dots, dashes or underscores", file=sys.stderr)
        return 2
    to = args.to or own_mailbox()
    if not to:
        print("watch.py: cannot tell this session's Orca mailbox; pass --to orca_session_id:<id> or a "
              "terminal handle", file=sys.stderr)
        return 2
    path = watches_dir() / f"{args.name}.json"
    old = load(path)
    if isinstance(old, dict) and live(old):
        print(f"watch.py: a watch named {args.name} is already running; stop it or pick another name",
              file=sys.stderr)
        return 2
    kind, target = next((k, v) for k, v in (("check", args.check), ("dispatch", args.dispatch), ("pr", args.pr))
                        if v is not None)
    stuck = args.stuck if args.stuck is not None else (1800 if kind == "dispatch" else None)
    state = {"name": args.name, "kind": kind, "target": target, "to": to, "every": args.every,
             "stuck": stuck, "for": args.for_, "until": args.until, "repo": args.repo,
             "started": time.time(), "cwd": os.getcwd()}
    save(path, state)
    command = " ".join(shlex.quote(p) for p in (sys.executable, os.path.abspath(__file__), "run", str(path)))
    opened = orca("terminal", "create", "--title", f"watch: {args.name}", "--command", command)
    handle = ((opened or {}).get("terminal") or {}).get("handle")
    if not handle:
        path.unlink(missing_ok=True)
        print("watch.py: Orca did not open the watch's terminal; is Orca running?", file=sys.stderr)
        return 4
    state = load(path) or state
    state["terminal"] = handle
    save(path, state)
    print(f"watch {args.name} armed in Orca terminal {handle}: {target_line(state)}; wakes {to}")
    return 0


def list_watches():
    for state in live_watches():
        print(f"{state['name']}\t{target_line(state)}\twakes {state['to']}\t{state.get('terminal', '')}")
    return 0


def stop_watch(name):
    path = watches_dir() / f"{name}.json"
    state = load(path)
    if not isinstance(state, dict):
        print(f"watch.py: no watch named {name}", file=sys.stderr)
        return 2
    if state.get("pid") and alive(state["pid"]):
        os.kill(int(state["pid"]), signal.SIGTERM)
    path.unlink(missing_ok=True)
    if state.get("terminal"):
        orca("terminal", "close", "--terminal", state["terminal"])
    print(f"watch {name} stopped")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(prog="watch.py", description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    s = sub.add_parser("start")
    s.add_argument("--name", required=True)
    what = s.add_mutually_exclusive_group(required=True)
    what.add_argument("--check")
    what.add_argument("--dispatch")
    what.add_argument("--pr", type=int)
    s.add_argument("--until", choices=("merge", "checks"), default="merge")
    s.add_argument("--repo")
    s.add_argument("--stuck", type=seconds)
    s.add_argument("--for", dest="for_", type=seconds, default=seconds("24h"))
    s.add_argument("--every", type=seconds, default=seconds("60s"))
    s.add_argument("--to")
    r = sub.add_parser("run")
    r.add_argument("state")
    sub.add_parser("list")
    t = sub.add_parser("stop")
    t.add_argument("name")
    args = parser.parse_args(argv)
    if args.command == "start":
        if args.until == "checks" and args.pr is None:
            parser.error("--until goes with --pr")
        return start(args)
    if args.command == "run":
        return run(args.state)
    if args.command == "list":
        return list_watches()
    return stop_watch(args.name)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
