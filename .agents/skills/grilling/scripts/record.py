#!/usr/bin/env python3
"""Start and check the record a grilling writes into, which later becomes the plan file.

Usage:
  record.py start <name> <subject...> [--agent <agent>]
  record.py check <plan.md>

start creates <plans>/<name>/plan.md, holds it for the agent's session, then checks it.
The plans directory is ${CREW_PLANS:-${CREW_HOME:-~/.crew}/plans}. The name must be
kebab-case of at most 40 characters, checked before anything is created. A file that already exists is left
untouched, not held, and only checked, so a second session continues the same record
without taking it over. The file's path is always the last line.

--agent <claude|codex|antigravity> takes the session id from that agent's own variable and
never from another's, since a session started from another agent's shell inherits both.
In an Orca chat, start also names the chat after the record.

check reads the Terms, Decisions, Open and Set aside sections and nothing else. It refuses, naming each line: a decision with no reason after "Why:", a
term with no source in parentheses or no meaning, and a question number used twice
across Decisions and Open. Otherwise it prints what is settled and open, the next
question's number and the agreed words.

Exits 0 on a sound record, 1 on a refused one, 2 on bad usage or an unreadable file.
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

AGENTS = {"claude": "CLAUDE_CODE_SESSION_ID", "codex": "CODEX_THREAD_ID", "antigravity": "ANTIGRAVITY_CONVERSATION_ID"}
SESSION_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*")
NAME_RE = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")
NAME_MAX = 40

SECTIONS = ("Terms", "Decisions", "Open", "Set aside")
FENCE_RE = re.compile(r"^\s*(```|~~~)")
LABEL_RE = re.compile(r"^- \*\*Q(\d+)\.")
ANY_Q_RE = re.compile(r"\bQ(\d+)\b")
WHY_RE = re.compile(r"\bWhy:(.*)$")
# A question may wait on another question, on a word still to be agreed or on a lookup.
WAITS_RE = re.compile(r"\bWaits on\b")
TERM_RE = re.compile(r"^- \*\*(.+?)\*\* \((.+?)\):(.*)$")
AGREED = "Agreed by the user on"
REMINDER = (
    'Before this round goes out, print "New words:" with each term in it that the user '
    'has not used or agreed to, or "New words: none". Agreed so far: the words above, '
    "and the words of the repo's glossary when it has one."
)


def plans_root():
    if plans := os.environ.get("CREW_PLANS"):
        return Path(plans).expanduser()
    return Path(os.environ.get("CREW_HOME") or "~/.crew").expanduser() / "plans"


def valid_name(name):
    return len(name) <= NAME_MAX and NAME_RE.fullmatch(name) is not None


def holder(agent):
    """The "<agent> <id>" that holds the record, or None when that agent's variable is not set."""
    sid = os.environ.get(AGENTS[agent], "").strip() if agent else ""
    return f"{agent} {sid}" if SESSION_RE.fullmatch(sid) else None


def repo_root():
    """The main checkout's folder, the same from every worktree, or the current folder outside git."""
    try:
        out = subprocess.run(["git", "worktree", "list", "--porcelain"], capture_output=True, text=True, timeout=10)
        first = out.stdout.partition("\n")[0]
        if out.returncode == 0 and first.startswith("worktree "):
            return os.path.realpath(first.removeprefix("worktree "))
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.realpath(os.getcwd())


def name_chat(name):
    """Name this Orca chat after the record so the user finds it in the sidebar. Fails open."""
    cli = os.environ.get("ORCA_CLI_COMMAND")
    if not cli or os.environ.get("ORCA_STRUCTURED_SESSION") != "1":
        return
    try:
        subprocess.run([cli, "chat", "rename", "--name", name, "--json"], capture_output=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


def template(name, subject, held):
    holding = f"Held by: {held}\n" if held else ""
    return (
        f"# {name}\n\nPhase: grilling.\nRepository: {repo_root()}\n{holding}\n"
        f"## Principle\n\nNot proposed yet.\n\n"
        f"## What this is for\n\n{subject}\n\n"
        "## Example\n\n## What I checked\n\n## Terms\n\n## Decisions\n\n## Open\n\n## Set aside\n"
    )


def entries(lines):
    """Map each of SECTIONS to its list items as (line number, text).

    An item is a `- ` line at column 0 outside code fences; indented lines after it
    are its continuation, so a reason wrapped onto the next line still counts.
    """
    out = {s: [] for s in SECTIONS}
    section, fenced, item = None, False, None
    for n, line in enumerate(lines, 1):
        if FENCE_RE.match(line):
            fenced, item = not fenced, None
            continue
        if fenced:
            continue
        if line.startswith("## "):
            title = line[3:].strip()
            section, item = (title if title in out else None), None
        elif section is None:
            continue
        elif line.startswith("- "):
            item = [n, line.rstrip()]
            out[section].append(item)
        elif item is not None and line[:1] in (" ", "\t") and line.strip():
            item[1] += " " + line.strip()
        else:
            item = None
    return {s: [tuple(i) for i in items] for s, items in out.items()}


def has_words(text):
    return re.search(r"\w", text) is not None


def check(text):
    """Return (problems, summary lines) for one record."""
    e = entries(text.splitlines())
    problems, labels, agreed = [], {}, []

    for n, item in e["Decisions"]:
        why = WHY_RE.search(item)
        if why is None:
            problems.append(f'line {n}: decision has no "Why:"')
        elif not has_words(why.group(1)):
            problems.append(f'line {n}: decision has nothing after "Why:"')

    for n, item in e["Terms"]:
        m = TERM_RE.match(item)
        if m is None or not has_words(m.group(2)):
            problems.append(f"line {n}: term has no (<where it comes from>) after the bold word")
            continue
        meaning = m.group(3).split(AGREED, 1)[0]
        if not has_words(meaning):
            problems.append(f"line {n}: term has no meaning after the colon")
        elif AGREED in m.group(3):
            agreed.append(m.group(1))

    for section in ("Decisions", "Open"):
        for n, item in e[section]:
            m = LABEL_RE.match(item)
            if m:
                labels.setdefault(int(m.group(1)), []).append(n)
    for q, at in sorted(labels.items()):
        if len(at) > 1:
            where = ", ".join(str(n) for n in at)
            problems.extend(f"line {n}: Q{q} appears more than once (lines {where})" for n in at)

    # Every Q<n> the four sections mention counts, so a number named only in a
    # "Waits on" or a set-aside point is never handed out again.
    mentioned = [int(q) for s in SECTIONS for _, item in e[s] for q in ANY_Q_RE.findall(item)]
    waiting = sum(1 for _, item in e["Open"] if WAITS_RE.search(item))
    summary = [
        f"{len(e['Decisions'])} settled · {len(e['Open']) - waiting} open · "
        f"{waiting} waiting · {len(e['Set aside'])} set aside",
        f"Next question: Q{max(mentioned, default=0) + 1}",
        "Agreed words: " + (", ".join(agreed) if agreed else "none yet"),
        REMINDER,
    ]
    return problems, summary


def run_check(path):
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as err:
        print(f"record.py: cannot read {path}: {err.strerror}", file=sys.stderr)
        return 2
    problems, summary = check(text)
    if problems:
        for p in problems:
            print(f"record.py: {path} {p}", file=sys.stderr)
        return 1
    print("\n".join(summary))
    return 0


def run_start(name, subject, held):
    if not valid_name(name):
        print(f'record.py: "{name}" does not fit: use kebab-case (lowercase letters, digits and hyphens), '
              f"at most {NAME_MAX} characters", file=sys.stderr)
        return 1
    path = plans_root() / name / "plan.md"
    if not path.exists():
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(template(name, subject, held), encoding="utf-8")
        except OSError as err:
            print(f"record.py: cannot write {path}: {err.strerror}", file=sys.stderr)
            return 2
        if held:
            name_chat(name)
        else:
            print("record.py: no session named (--agent with that agent's variable set), "
                  "so the record is held by no session", file=sys.stderr)
    rc = run_check(path)
    print(path)
    return rc


def main():
    parser = argparse.ArgumentParser(prog="record.py", allow_abbrev=False)
    commands = parser.add_subparsers(dest="command", required=True)
    start = commands.add_parser("start", allow_abbrev=False)
    start.add_argument("name")
    start.add_argument("subject", nargs="+")
    start.add_argument("--agent", choices=AGENTS)
    commands.add_parser("check", allow_abbrev=False).add_argument("plan", type=Path)
    args = parser.parse_args()
    if args.command == "check":
        return run_check(args.plan)
    return run_start(args.name, " ".join(args.subject), holder(args.agent))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
