#!/usr/bin/env python3
"""Wakes a crew coordinator through Orca mail when something it waits on moves, for any agent.

  watch.py start (--dispatch <id> | --pr <number> | --check <command> --name <name>) [options]
  watch.py list
  watch.py stop <name>

start opens an Orca terminal titled "watch: <name>" that runs the loop (watch.py run <state>), so
Victor sees every watch and closing its tab stops it. The loop spends no model tokens. When it has
something to say, it sends one handoff mail, which wakes an idle chat where status mail does not
(docs/experiments.md #77, #79), and closes its terminal. Arming a name that is already watched replaces
that watch, which is how a new chief takes a watch over and how a watch is armed again.

  --dispatch <id>    an Orca worker: ends without mail when the worker settles, because Orca's own
                     mail reports that; wakes when it waits on a person or shows no progress. The
                     mail goes to the worker's Run, so it reaches whoever coordinates the Run now.
  --pr <number>      a GitHub pull request: wakes when it merges or closes, or a check fails that
                     was not failing when the watch started; with --until checks, also when every
                     check has finished. A pull request already merged or closed is refused.
  --check <command>  a bash command run each tick: exit 0 wakes with its output; 1 keeps waiting;
                     any other code three ticks in a row wakes, since the check itself is broken.
  --name <name>      the watch's name; a dispatch watch defaults to its id, a pull request watch
                     to pr-<repository>-<number>.
  --stuck <time>     wake when the check's output, or the worker's activity, stays the same this
                     long (a --dispatch watch defaults to 30m).
  --for <time>       wake when this long passes with nothing else (default 24h).
  --every <time>     time between ticks (default 60s). Times are <n>s, <n>m or <n>h.
  --agent <agent>    the agent you run as (claude, codex or antigravity), to find this session's
                     terminal when its shell does not say.
  --to <mailbox>     who wakes, instead of this session or the worker's Run.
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
# The loop records its pid within a moment of start; a watch with no pid file is live this long.
START_GRACE = 120
OUTPUT_TAIL = 30
HERE = Path(__file__).resolve().parent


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


def own_mailbox(agent=None):
    """This session's Orca mailbox: a chat by its session id, a terminal by its handle. Claude Code strips
    the handle from its tools' and hooks' shells (docs/experiments.md #70), so with the agent known,
    orca-handle.sh finds it in the processes above."""
    if os.environ.get("ORCA_STRUCTURED_SESSION") == "1" and os.environ.get("ORCA_AGENT_SESSION_ID"):
        return f"orca_session_id:{os.environ['ORCA_AGENT_SESSION_ID']}"
    if os.environ.get("ORCA_TERMINAL_HANDLE"):
        return os.environ["ORCA_TERMINAL_HANDLE"]
    if agent:
        try:
            found = subprocess.run([str(HERE / "orca-handle.sh"), "--agent", agent],
                                   capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.SubprocessError):
            return None
        return (found.stdout.strip() or None) if found.returncode == 0 else None
    return None


def orca(*args, timeout=30):
    """An Orca CLI call's result, or None when Orca did not answer with one."""
    try:
        done = subprocess.run([orca_cli(), *args, "--json"], capture_output=True, text=True, timeout=timeout)
        reply = json.loads(done.stdout)
    except (OSError, subprocess.SubprocessError, ValueError):
        return None
    return reply.get("result") if isinstance(reply, dict) and reply.get("ok", True) else None


def state_path(name):
    return watches_dir() / f"{name}.json"


def pid_path(name):
    return watches_dir() / f"{name}.pid"


def loop_pid(name):
    """The pid of this watch's loop while it runs. The command line must still be this watch's loop,
    so a pid reused by another process after an unclean exit never counts, and is never signalled."""
    try:
        pid = int(pid_path(name).read_text().strip())
        command = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True,
                                 text=True, timeout=5).stdout
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    return pid if f"watch.py run {state_path(name)}" in command else None


def live(state):
    """A watch is live while its loop runs, or for a moment after start before the loop recorded itself."""
    if loop_pid(state["name"]):
        return True
    return not pid_path(state["name"]).exists() and time.time() - state.get("started", 0) < START_GRACE


def load(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def save(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(data if isinstance(data, str) else json.dumps(data, indent=1))
    os.replace(tmp, path)


def forget(name):
    for path in (state_path(name), pid_path(name)):
        path.unlink(missing_ok=True)


def live_watches():
    """Every live watch's state, for list and for the crew's Stop hook."""
    found = []
    for path in sorted(watches_dir().glob("*.json")):
        state = load(path)
        if isinstance(state, dict) and state.get("name") and live(state):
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

def probe_check(state, _memory):
    try:
        done = subprocess.run(["bash", "-c", state["target"]], capture_output=True, text=True,
                              timeout=max(state["every"] * 2, 120))
    except subprocess.TimeoutExpired:
        return "error", "the check did not finish in time", None
    output = (done.stdout + done.stderr).strip()
    if done.returncode == 0:
        return "done", output, None
    if done.returncode == 1:
        return None, output, done.stdout + "\0" + done.stderr
    return "error", f"exit {done.returncode}\n{output}", None


def probe_dispatch(state, _memory):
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
    """A gh call's (exit code, stdout, stderr), or None when gh could not run."""
    repo = ["--repo", state["repo"]] if state.get("repo") else []
    try:
        done = subprocess.run(["gh", *args, *repo], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    return done.returncode, done.stdout, done.stderr


def read_pr(state):
    """The pull request's {"state", "url"}, or None when gh could not read it."""
    got = gh(state, "pr", "view", str(state["target"]), "--json", "state,url")
    try:
        pr = json.loads(got[1]) if got else None
    except ValueError:
        return None
    return pr if isinstance(pr, dict) and pr.get("state") else None


def read_checks(state):
    """The pull request's checks as [{"name", "bucket"}], [] when gh says it has none, None when gh could
    not read them. gh exits non-zero while checks pend or fail, so the output decides, not the exit code."""
    got = gh(state, "pr", "checks", str(state["target"]), "--json", "name,bucket")
    if got is None:
        return None
    try:
        checks = json.loads(got[1])
        return checks if isinstance(checks, list) else None
    except ValueError:
        return [] if "no checks reported" in got[2] else None


def probe_pr(state, memory):
    pr = read_pr(state)
    if pr is None:
        return "error", "gh could not read the pull request", None
    if pr["state"] in ("MERGED", "CLOSED"):
        return pr["state"].lower(), pr.get("url", ""), None
    checks = read_checks(state)
    if checks is None:
        return "error", "gh could not read the pull request's checks", None
    failing = {c["name"] for c in checks if c.get("bucket") in ("fail", "cancel")}
    # What already failed when the watch started is not news: only a new failure wakes.
    at_start = state.get("failing_at_start")
    baseline = memory.setdefault("failing", failing if at_start is None else set(at_start))
    new = failing - baseline
    if new:
        return "a check failed", ", ".join(sorted(new)), None
    if state.get("until") == "checks":
        if checks and not any(c.get("bucket") == "pending" for c in checks):
            summary = ", ".join(f"{c['name']}: {c.get('bucket')}" for c in checks)
            return "checks finished", summary, None
        if not checks and time.time() - state["started"] > NO_CHECKS_GRACE:
            return "no checks reported", "", None
    return None, "", None


PROBES = {"check": probe_check, "dispatch": probe_dispatch, "pr": probe_pr}


def mail(state, news, detail):
    body = [f'The watch "{state["name"]}" ended: {news}.', target_line(state)]
    tail = "\n".join(detail.splitlines()[-OUTPUT_TAIL:]) if detail else ""
    if tail:
        body += ["", "What it saw last:", "```", tail, "```"]
    body += ["", "This says what the watch saw, not why: look before acting. Arm it again to keep waiting."]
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
    if not isinstance(state, dict) or not state.get("name"):
        print(f"watch.py: cannot read {path}", file=sys.stderr)
        return 4
    name = state["name"]
    # Only the loop writes the pid file and only start writes the state, so neither overwrites the other.
    save(pid_path(name), str(os.getpid()))
    # A check runs where it was armed, wherever Orca opened the terminal.
    if os.path.isdir(state.get("cwd") or ""):
        os.chdir(state["cwd"])

    def mine():
        return (load(path) or {}).get("armed") == state["armed"]

    def stop(*_):
        if mine():
            forget(name)
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGHUP, stop)
    print(f"watch {name}: {target_line(state)}; wakes {state['to']}", flush=True)

    probe, memory, errors, tries = PROBES[state["kind"]], {}, 0, 0
    last_print, changed_at = None, time.time()
    news = detail = None
    while True:
        if not mine():
            print(f"watch {name}: armed again elsewhere; this loop ends", flush=True)
            return 0
        if news is None:
            event, detail, fingerprint = probe(state, memory)
            now = time.time()
            if event == "quiet":
                print(f"watch {name}: the worker settled; Orca reports it", flush=True)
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
                print(f"watch {name}: woke {state['to']}: {news}", flush=True)
                break
            if tries >= SEND_TRIES:
                print(f"watch {name}: could not send its mail ({news}); this terminal stays open",
                      file=sys.stderr, flush=True)
                forget(name)
                return 4
        time.sleep(state["every"])
    forget(name)
    close_own_terminal()
    return 0


def default_name(args):
    if args.dispatch:
        return args.dispatch
    if args.pr is not None:
        pr = read_pr({"target": args.pr, "repo": args.repo})
        m = re.search(r"github\.com/[^/]+/([^/]+)/pull/", (pr or {}).get("url", ""))
        return f"pr-{m.group(1) if m else 'repo'}-{args.pr}"
    return None


def stop_loop(name):
    """Ends a watch's loop and terminal, if it runs. True when there was one."""
    state = load(state_path(name))
    pid = loop_pid(name)
    if pid:
        os.kill(pid, signal.SIGTERM)
    forget(name)
    if isinstance(state, dict) and state.get("terminal"):
        orca("terminal", "close", "--terminal", state["terminal"])
    return isinstance(state, dict)


def start(args):
    name = args.name or default_name(args)
    if not name:
        print("watch.py: a --check watch needs --name", file=sys.stderr)
        return 2
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,80}", name):
        print("watch.py: a name is 1 to 80 letters, digits, dots, dashes or underscores", file=sys.stderr)
        return 2
    owner = own_mailbox(args.agent)
    kind, target = next((k, v) for k, v in (("check", args.check), ("dispatch", args.dispatch), ("pr", args.pr))
                        if v is not None)
    to = args.to
    if not to and kind == "dispatch":
        run_id = (orca("orchestration", "worker-show", "--dispatch", target) or {}).get("runId")
        to = f"run:{run_id}" if run_id else None
    to = to or owner
    if not to:
        print("watch.py: cannot tell this session's Orca mailbox; pass --agent <agent>, or --to "
              "orca_session_id:<id> or a terminal handle", file=sys.stderr)
        return 2
    failing_at_start = None
    if kind == "pr":
        pr = read_pr({"target": target, "repo": args.repo})
        if pr and pr["state"] in ("MERGED", "CLOSED"):
            print(f"watch.py: pull request {target} is already {pr['state'].lower()}; nothing to wait on",
                  file=sys.stderr)
            return 2
        checks = read_checks({"target": target, "repo": args.repo})
        if checks is not None:
            failing_at_start = sorted(c["name"] for c in checks if c.get("bucket") in ("fail", "cancel"))
    replaced = stop_loop(name)
    stuck = args.stuck if args.stuck is not None else (1800 if kind == "dispatch" else None)
    state = {"name": name, "kind": kind, "target": target, "to": to, "owner": owner or to,
             "every": args.every, "stuck": stuck, "for": args.for_, "until": args.until, "repo": args.repo,
             "failing_at_start": failing_at_start,
             "started": time.time(), "armed": f"{os.getpid()}-{time.time()}", "cwd": os.getcwd()}
    path = state_path(name)
    save(path, state)
    command = " ".join(shlex.quote(p) for p in (sys.executable, os.path.abspath(__file__), "run", str(path)))
    opened = orca("terminal", "create", "--title", f"watch: {name}", "--command", command)
    handle = ((opened or {}).get("terminal") or {}).get("handle")
    if not handle:
        forget(name)
        print("watch.py: Orca did not open the watch's terminal; is Orca running?", file=sys.stderr)
        return 4
    # The loop reads the state once, at its start, and never writes it, so adding the terminal is safe.
    state["terminal"] = handle
    save(path, state)
    again = " (replacing the one armed before)" if replaced else ""
    print(f"watch {name} armed{again} in Orca terminal {handle}: {target_line(state)}; wakes {to}")
    return 0


def list_watches():
    for state in live_watches():
        print(f"{state['name']}\t{target_line(state)}\twakes {state['to']}\t{state.get('terminal', '')}")
    return 0


def stop_watch(name):
    if not stop_loop(name):
        print(f"watch.py: no watch named {name}", file=sys.stderr)
        return 2
    print(f"watch {name} stopped")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(prog="watch.py", description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    s = sub.add_parser("start")
    what = s.add_mutually_exclusive_group(required=True)
    what.add_argument("--check")
    what.add_argument("--dispatch")
    what.add_argument("--pr", type=int)
    s.add_argument("--name")
    s.add_argument("--until", choices=("merge", "checks"), default="merge")
    s.add_argument("--repo")
    s.add_argument("--stuck", type=seconds)
    s.add_argument("--for", dest="for_", type=seconds, default=seconds("24h"))
    s.add_argument("--every", type=seconds, default=seconds("60s"))
    s.add_argument("--agent", choices=("claude", "codex", "antigravity"))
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
