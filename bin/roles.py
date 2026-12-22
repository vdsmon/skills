#!/usr/bin/env python3
"""Mark this session as the crew's architect. Hooks and checkpoints use the same reader.

  crew role set [--agent <harness> | --session <harness> <id>] [--notebook <path>]
  crew role status [--agent <harness> | --session <harness> <id>]
  crew role clear [--agent <harness> | --session <harness> <id>]

With neither flag the harness comes from the session variable it sets. A harness without crew hooks is generic.
"""

import os
import re
import sys
from pathlib import Path
from uuid import uuid4

ROLE = SKILL = "architect"
# The harnesses with crew hooks, and the variable each one names its session in.
HARNESSES = {"claude": "CLAUDE_CODE_SESSION_ID", "codex": "CODEX_THREAD_ID", "antigravity": "ANTIGRAVITY_CONVERSATION_ID"}
GENERIC = "generic"


class Unusable(Exception):
    """A command line or environment that names no single session."""


def crew_home():
    return Path(os.environ.get("CREW_HOME") or "~/.agents/.crew").expanduser()


def save(path, text):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    temp = path.with_name(uuid4().hex)
    try:
        with temp.open("x") as f:
            temp.chmod(0o600)
            f.write(text)
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def valid_session(sid):
    return re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*", sid) is not None


def marker(harness, sid):
    return crew_home() / "roles" / f"{harness}-{sid}"


def select(harness, sid, role, binding=""):
    path = marker(harness, sid)
    save(path, role + "\n" + binding)
    return path


def read(harness, sid):
    """(role, checkpoint binding), or (None, "") for a session without the role."""
    try:
        role, _, binding = marker(harness, sid).read_text().partition("\n")
    except FileNotFoundError:
        return None, ""
    return (role, binding) if role == ROLE else (None, "")


def lookup(sid):
    """For the hooks: the one harness on which this session has the role."""
    if not valid_session(sid):
        return 1
    try:
        matches = [harness for harness in HARNESSES if read(harness, sid)[0]]
    except (OSError, UnicodeError):
        return 1
    if len(matches) != 1:
        return 1
    print(matches[0], SKILL)
    return 0


def find_session(agent, session):
    """(harness, session id), with no id for a generic harness."""
    if session:
        harness, sid = session
        if harness not in HARNESSES:
            raise Unusable(f"--session takes one of {', '.join(HARNESSES)}, not '{harness}'")
    else:
        harness = agent
        if not harness:
            present = [name for name, variable in HARNESSES.items() if os.environ.get(variable)]
            if len(present) > 1:
                raise Unusable(f"this shell carries sessions of {' and '.join(present)}: name yours with --agent")
            harness = present[0] if present else GENERIC
        if harness == GENERIC:
            return GENERIC, None
        sid = os.environ.get(HARNESSES[harness], "").strip()
        if not sid:
            raise Unusable(f"{HARNESSES[harness]} is not set, so this is not a {harness} session")
    if not valid_session(sid):
        raise Unusable(f"'{sid}' is not a session id (letters, digits and hyphens)")
    return harness, sid


def set_role(harness, sid, notebook):
    folder = None
    if notebook is not None:
        if harness != "codex":
            raise Unusable(f"--notebook binds checkpoints for codex only, not {harness}")
        from lab_compact import bind
        try:
            folder = bind(sid, notebook)
        except (ValueError, OSError) as err:
            raise Unusable(f"cannot bind checkpoints: {err}")
    elif harness != GENERIC:
        select(harness, sid, ROLE)
    if harness == GENERIC:
        print(f"Role set: {ROLE} ({GENERIC})")
        print("Host guide: none (no host hooks installed; keep state in artifacts on disk)")
        return
    root = Path(__file__).resolve().parent.parent
    print(f"Role set: {ROLE} ({harness} {sid})")
    print(f"Host guide: {root}/.agents/skills/{SKILL}/hosts/{harness}.md")
    if folder:
        print(f"Checkpoint dir: {folder}")


def show_role(harness, sid):
    if harness == GENERIC:
        print(f"Role not tracked ({GENERIC}: no host hooks installed)")
    elif read(harness, sid)[0]:
        print(f"Role active: {ROLE} ({harness} {sid})")
    else:
        print(f"Role not set ({harness} {sid})")


def clear_role(harness, sid):
    if harness == GENERIC:
        print(f"Nothing to clear ({GENERIC}: no host hooks installed)")
        return
    marker(harness, sid).unlink(missing_ok=True)
    print(f"Role cleared ({harness} {sid})")


def main(args):
    if len(args) == 1 and args[0] not in ("set", "status", "clear") and not args[0].startswith("-"):
        return lookup(args[0])

    import argparse

    parser = argparse.ArgumentParser(prog="crew role", usage=__doc__.split("\n\n")[1].strip(), allow_abbrev=False)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("set", "status", "clear"):
        command = commands.add_parser(name, prog=f"crew role {name}", allow_abbrev=False)
        named = command.add_mutually_exclusive_group()
        named.add_argument("--agent", choices=[*HARNESSES, GENERIC])
        named.add_argument("--session", nargs=2, metavar=("HARNESS", "ID"))
        if name == "set":
            command.add_argument("--notebook", metavar="PATH")
    given = parser.parse_args(args)
    try:
        harness, sid = find_session(given.agent, given.session)
        if given.command == "set":
            set_role(harness, sid, given.notebook)
        elif given.command == "status":
            show_role(harness, sid)
        else:
            clear_role(harness, sid)
    except (Unusable, OSError, UnicodeError) as err:
        print(f"crew role: {err}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
