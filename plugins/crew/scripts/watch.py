#!/usr/bin/env python3
"""Wakes a crew coordinator through Orca mail when something it waits on moves, for any agent.

  watch.py start (--dispatch <id> | --pr <number> | --check <command> --name <name>) [options]
  watch.py list
  watch.py stop <name>

start opens an Orca terminal titled "watch: <name>" that runs the loop (watch.py run <state>), so
Victor sees every watch and closing its tab stops it. The loop spends no model tokens. When it has
something to say, it sends one handoff mail, which wakes an idle chat where status mail does not
(docs/experiments.md #77, #79), and closes its terminal.

The mail goes to an Orca Run when there is one: a worker's own Run, or else the Run this session
coordinates. Orca delivers Run mail to whoever coordinates the Run now, so a chief who takes a Run
over gets its watches' mail without arming anything again. Outside a Run it goes to this session.
Arming a name that is already watched replaces that watch.

  --dispatch <id>    an Orca worker: ends without mail when the worker settles, because Orca's own
                     mail reports that; wakes when it waits on a person or shows no progress.
  --pr <number>      a GitHub pull request: wakes when it merges or closes, or a check turns to
                     failing; with --until checks, also when every check has finished. A pull
                     request already merged or closed is refused.
  --check <command>  a bash command run each tick: exit 0 wakes with its output; 1 keeps waiting;
                     any other code three ticks in a row wakes, since the check itself is broken.
  --name <name>      the watch's name; a dispatch watch defaults to its id, a pull request watch
                     to pr-<owner>-<repository>-<number>.
  --stuck <time>     wake when the check's output, or the worker's activity, stays the same this
                     long (a --dispatch watch defaults to 30m).
  --for <time>       wake when this long passes with nothing else (default 24h).
  --every <time>     time between ticks (default 60s). Times are <n>s, <n>m or <n>h.
  --agent <agent>    the agent you run as (claude, codex or antigravity), to find this session's
                     terminal when its shell does not say.
  --to <mailbox>     who wakes, instead of the Run or this session.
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
FAILING = {"fail", "cancel"}
# A failing check, or Orca not answering, wakes only after this many ticks in a row: one blip is not news.
ERRORS_TO_WAKE = 3
# A mail that cannot be sent is retried each tick this many times, then the terminal stays open with why.
SEND_TRIES = 10
# A pull request may show no checks for a while after it opens; past this, "no checks" is the answer.
NO_CHECKS_GRACE = 300
# The loop records itself within a moment of start; a watch whose loop has not yet is live this long.
START_GRACE = 120
OUTPUT_TAIL = 30
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,79}")
HERE = Path(__file__).resolve().parent


class Usage(Exception):
    pass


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


def call(argv, timeout):
    """A command's CompletedProcess with its output decoded whatever bytes it printed, or None."""
    try:
        return subprocess.run(argv, capture_output=True, text=True, encoding="utf-8", errors="replace",
                              timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def own_mailbox(agent=None):
    """This session's Orca mailbox: a chat by its session id, a terminal by its handle. Claude Code strips
    the handle from its tools' and hooks' shells (docs/experiments.md #70), so with the agent known,
    orca-handle.sh finds it in the processes above."""
    if os.environ.get("ORCA_STRUCTURED_SESSION") == "1" and os.environ.get("ORCA_AGENT_SESSION_ID"):
        return f"orca_session_id:{os.environ['ORCA_AGENT_SESSION_ID']}"
    if os.environ.get("ORCA_TERMINAL_HANDLE"):
        return os.environ["ORCA_TERMINAL_HANDLE"]
    if agent:
        found = call([str(HERE / "orca-handle.sh"), "--agent", agent], 10)
        if found and found.returncode == 0:
            return found.stdout.strip() or None
    return None


def orca(*args, timeout=30):
    """An Orca CLI call's result, or None when Orca did not answer with one."""
    done = call([orca_cli(), *args, "--json"], timeout)
    try:
        reply = json.loads(done.stdout) if done else None
    except ValueError:
        return None
    return reply.get("result") if isinstance(reply, dict) and reply.get("ok", True) else None


def state_path(name):
    """The state file of a watch name; a name that is not one, such as a path, is refused before any file."""
    if not NAME.fullmatch(name or ""):
        raise Usage(f"'{name}' is not a watch name: 1 to 80 letters, digits, dots, dashes or underscores")
    return watches_dir() / f"{name}.json"


def loop_path(name):
    """Written by the loop alone, never by start: its pid and its terminal."""
    return watches_dir() / f"{name}.loop"


def loop_of(name):
    """The running loop's {"pid", "terminal"}. The pid's command line must still be this watch's loop, so a
    pid reused by another process after an unclean exit never counts, and is never signalled."""
    try:
        loop = json.loads(loop_path(name).read_text(encoding="utf-8"))
        pid = int(loop["pid"])
    except (OSError, ValueError, KeyError, TypeError):
        return None
    shown = call(["ps", "-o", "command=", "-p", str(pid)], 5)
    return loop if shown and f"watch.py run {state_path(name)}" in shown.stdout else None


def live(state):
    """A watch is live while its loop runs, or for a moment after start before the loop recorded itself."""
    if loop_of(state["name"]):
        return True
    return not loop_path(state["name"]).exists() and time.time() - state.get("started", 0) < START_GRACE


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
        json.dump(data, fh, indent=1)
    os.replace(tmp, path)


def forget(name):
    for path in (state_path(name), loop_path(name)):
        path.unlink(missing_ok=True)


def live_watches():
    """Every live watch's state, for list and for the crew's Stop hook."""
    found = []
    for path in sorted(watches_dir().glob("*.json")):
        state = load(path)
        if isinstance(state, dict) and NAME.fullmatch(str(state.get("name"))) and live(state):
            found.append(state)
    return found


def target_line(state):
    kind, target = state.get("kind"), state.get("target")
    if kind == "check":
        return f"Check: {target} (in {state.get('cwd')})"
    if kind == "dispatch":
        return f"Worker: dispatch {target}"
    repo = f" in {state['repo']}" if state.get("repo") else ""
    until = ", until its checks finish" if state.get("until") == "checks" else ""
    return f"Pull request: #{target}{repo}{until}"


# Each probe returns (event, detail, fingerprint): event is None to keep waiting, "quiet" to end without
# mail, "error" for a failed read, or the short news a wake carries; fingerprint is what progress changes.

def probe_check(state, _memory):
    done = call(["bash", "-c", state["target"]], max(state["every"] * 2, 120))
    if done is None:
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


def gh(repo, *args):
    return call(["gh", *args, *(["--repo", repo] if repo else [])], 60)


def read_pr(number, repo):
    """The pull request's {"state", "url"}, or None when gh could not read it."""
    got = gh(repo, "pr", "view", str(number), "--json", "state,url")
    try:
        pr = json.loads(got.stdout) if got else None
    except ValueError:
        return None
    return pr if isinstance(pr, dict) and pr.get("state") else None


def read_checks(number, repo):
    """The pull request's checks as {"<workflow>/<name>": bucket}, {} when gh says it has none, None when gh
    could not read them. gh exits non-zero while checks pend or fail, so the output decides, not the code."""
    got = gh(repo, "pr", "checks", str(number), "--json", "workflow,name,bucket")
    if got is None:
        return None
    try:
        checks = json.loads(got.stdout)
    except ValueError:
        return {} if "no checks reported" in got.stderr else None
    if not isinstance(checks, list):
        return None
    return {f"{c.get('workflow') or ''}/{c.get('name')}": c.get("bucket") for c in checks if isinstance(c, dict)}


def probe_pr(state, memory):
    pr = read_pr(state["target"], state.get("repo"))
    if pr is None:
        return "error", "gh could not read the pull request", None
    if pr["state"] in ("MERGED", "CLOSED"):
        return pr["state"].lower(), pr.get("url", ""), None
    checks = read_checks(state["target"], state.get("repo"))
    if checks is None:
        return "error", "gh could not read the pull request's checks", None
    # A check that turns to failing is news; one that was already failing at the last look is not, so a
    # rerun that fails again wakes too, after it went pending in between.
    before = memory.get("checks", state.get("checks_at_start") or {})
    memory["checks"] = checks
    turned = sorted(k.lstrip("/") for k, bucket in checks.items() if bucket in FAILING and before.get(k) not in FAILING)
    if turned:
        return "a check failed", ", ".join(turned), None
    if state.get("until") == "checks":
        if checks and "pending" not in checks.values():
            return "checks finished", ", ".join(f"{k.lstrip('/')}: {b}" for k, b in sorted(checks.items())), None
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
    if not isinstance(state, dict) or not NAME.fullmatch(str(state.get("name"))):
        print(f"watch.py: cannot read {path}", file=sys.stderr)
        return 4
    name = state["name"]

    def mine():
        return (load(path) or {}).get("armed") == state["armed"]

    def end():
        if mine():
            forget(name)
        close_own_terminal()

    def stop(*_):
        end()
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGHUP, stop)
    if not mine():
        close_own_terminal()
        return 0
    save(loop_path(name), {"pid": os.getpid(), "terminal": os.environ.get("ORCA_TERMINAL_HANDLE")})
    # A check runs where it was armed, wherever Orca opened the terminal.
    if os.path.isdir(state.get("cwd") or ""):
        os.chdir(state["cwd"])
    print(f"watch {name}: {target_line(state)}; wakes {state['to']}", flush=True)

    probe, memory, errors, tries = PROBES[state["kind"]], {}, 0, 0
    last_print, changed_at = None, time.time()
    news = detail = None
    while True:
        if not mine():
            print(f"watch {name}: armed again elsewhere; this loop ends", flush=True)
            close_own_terminal()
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
                if mine():
                    forget(name)
                return 4
        time.sleep(state["every"])
    end()
    return 0


def default_name(args):
    if args.dispatch:
        return args.dispatch
    if args.pr is not None:
        pr = read_pr(args.pr, args.repo)
        m = re.search(r"github\.com/([^/]+)/([^/]+)/pull/", (pr or {}).get("url", ""))
        return f"pr-{m.group(1)}-{m.group(2)}-{args.pr}" if m else None
    return None


def stop_loop(name):
    """Ends a watch: its loop closes its own terminal. True when there was a watch."""
    known = state_path(name).exists() or loop_path(name).exists()
    loop = loop_of(name)
    if loop:
        os.kill(int(loop["pid"]), signal.SIGTERM)
    forget(name)
    return known


def recipient(kind, target, owner):
    """A worker's own Run, else the Run this session coordinates, else this session."""
    if kind == "dispatch":
        run_id = (orca("orchestration", "worker-show", "--dispatch", target) or {}).get("runId")
    else:
        run_id = (orca("orchestration", "run-current") or {}).get("runId")
    return f"run:{run_id}" if run_id else owner


def start(args):
    name = args.name or default_name(args)
    if not name:
        raise Usage("a --check watch needs --name; a --pr watch needs --name when gh cannot read the pull request")
    path = state_path(name)
    owner = own_mailbox(args.agent)
    kind, target = next((k, v) for k, v in (("check", args.check), ("dispatch", args.dispatch), ("pr", args.pr))
                        if v is not None)
    to = args.to or recipient(kind, target, owner)
    if not to:
        raise Usage("cannot tell this session's Orca mailbox; pass --agent <agent>, or --to "
                    "orca_session_id:<id> or a terminal handle")
    checks_at_start = None
    if kind == "pr":
        pr = read_pr(target, args.repo)
        if pr and pr["state"] in ("MERGED", "CLOSED"):
            raise Usage(f"pull request {target} is already {pr['state'].lower()}; nothing to wait on")
        checks_at_start = read_checks(target, args.repo)
    replaced = stop_loop(name)
    stuck = args.stuck if args.stuck is not None else (1800 if kind == "dispatch" else None)
    # Written once, before the loop exists: the loop only reads it, and writes its own file beside it.
    save(path, {"name": name, "kind": kind, "target": target, "to": to, "owner": owner or to,
                "every": args.every, "stuck": stuck, "for": args.for_, "until": args.until, "repo": args.repo,
                "checks_at_start": checks_at_start, "started": time.time(),
                "armed": f"{os.getpid()}-{time.time()}", "cwd": os.getcwd()})
    command = " ".join(shlex.quote(p) for p in (sys.executable, os.path.abspath(__file__), "run", str(path)))
    opened = orca("terminal", "create", "--title", f"watch: {name}", "--command", command)
    handle = ((opened or {}).get("terminal") or {}).get("handle")
    if not handle:
        forget(name)
        print("watch.py: Orca did not open the watch's terminal; is Orca running?", file=sys.stderr)
        return 4
    again = " (replacing the one armed before)" if replaced else ""
    print(f"watch {name} armed{again} in Orca terminal {handle}: {target_line(load(path) or {})}; wakes {to}")
    return 0


def list_watches():
    for state in live_watches():
        terminal = (loop_of(state["name"]) or {}).get("terminal") or ""
        stuck = f"stuck after {state['stuck'] // 60} min" if state.get("stuck") else "no stuck limit"
        print(f"{state['name']}\t{target_line(state)}\t{stuck}\twakes {state['to']}\t{terminal}")
    return 0


def stop_watch(name):
    if not stop_loop(name):
        raise Usage(f"no watch named {name}")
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
    try:
        if args.command == "start":
            if args.until == "checks" and args.pr is None:
                parser.error("--until goes with --pr")
            return start(args)
        if args.command == "run":
            return run(args.state)
        if args.command == "list":
            return list_watches()
        return stop_watch(args.name)
    except Usage as e:
        print(f"watch.py: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
