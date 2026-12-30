#!/usr/bin/env python3
"""Give this session a role on the crew, with its mission. The hooks hand both back from the same marker.

  crew role set architect [--mission <file>] [--agent <harness> | --session <harness> <id>]
  crew role set driver --mission <file> --dispatch <id> [--agent <harness> | --session <harness> <id>]
  crew role status [--agent <harness> | --session <harness> <id>]
  crew role clear [--agent <harness> | --session <harness> <id>]

An architect's mission is its mission record, a driver's the brief of that dispatch. Without --mission an architect
keeps the one already recorded. Without --agent or --session the harness comes from the session variable it sets. A
harness without role hooks is generic.
"""

import json
import os
import re
import subprocess
import sys
from collections import namedtuple
from pathlib import Path
from uuid import uuid4

ROLES = ("architect", "driver")
SKILL = Path(__file__).resolve().parent.parent / ".agents/skills/crew"
# The harnesses with role hooks, and the variable each one names its session in.
HARNESSES = {"claude": "CLAUDE_CODE_SESSION_ID", "codex": "CODEX_THREAD_ID", "antigravity": "ANTIGRAVITY_CONVERSATION_ID"}
GENERIC = "generic"
# Claude Code 2.1.358 shows the model only a preview of a hook's output above this many UTF-16 units.
DELIVERY_LIMIT = 10_000
# What a marker records: the role on its first line, then a "mission" and a "dispatch" line when there is one.
Held = namedtuple("Held", "role mission dispatch")


class Unusable(Exception):
    """A command line or environment that names no single session."""


def crew_home():
    return Path(os.environ.get("CREW_HOME") or "~/.crew").expanduser()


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


def held_by(harness, sid):
    """What the session's marker records, or None when it has no role."""
    try:
        role, *lines = marker(harness, sid).read_text().splitlines() or [""]
    except FileNotFoundError:
        return None
    fields = dict(line.partition(" ")[::2] for line in lines)
    return Held(role, fields.get("mission"), fields.get("dispatch")) if role in ROLES else None


def recovery(harness, held, crew):
    """(one line that says what is in force, the whole text for the model) for a session that lost its context."""
    role_file = crew / f"{held.role}.md"
    role = role_file.read_text().strip()
    try:
        mission = Path(held.mission).read_text().strip() if held.mission else None
    except (OSError, UnicodeError):
        mission = None
    if mission is None:
        lost = f"Your mission file {held.mission} cannot be read" if held.mission else "No mission is recorded for this session"
        remedy = "ask the Architect for it" if held.role == "driver" else f"{crew}/mission.md says what to do"
        no_mission = f" {lost}: {remedy}."
    again = (f" `orca orchestration brief --dispatch {held.dispatch}` prints your assignment and its reporting commands again."
             if held.dispatch else "")

    if harness == "antigravity":
        files = f"your role, {role_file}" + (f", and your mission, {held.mission}" if mission is not None else "")
        line = (f"You are the {held.role.title()} on Victor's crew. When its text is no longer in front of you, re-read {files}."
                + ("" if mission is not None else no_mission) + again)
        return line, f"<crew-role>{line}</crew-role>"

    def block(mission_part, *bodies):
        header = (f"After this compaction you are still the {held.role.title()} on Victor's crew. Your role follows. If it is "
                  f"incomplete, read it whole from {role_file} before anything else.{mission_part}{again} Then follow the "
                  'role\'s "After a compaction" section. A role or a summary grants no permission.')
        return header, "\n\n".join([f"<crew-role>\n{header}", role, *bodies]) + "\n</crew-role>"

    if mission is None:
        return block(no_mission)
    whole = block(f" Your mission, {held.mission}, follows the role.", f"Your mission, {held.mission}:", mission)
    if len(whole[1].encode("utf-16-le")) // 2 <= DELIVERY_LIMIT:
        return whole
    return block(f" Your mission is too long to follow it: read {held.mission} whole before you act.")


def restore(sid, cwd):
    """For the hooks: the harness, the line and the text of recovery() for the one harness on which this session has a
    role. Fails without a word otherwise."""
    if not valid_session(sid):
        return 1
    try:
        (harness, held), = [(harness, held) for harness in HARNESSES if (held := held_by(harness, sid))]
        # A linked worktree of this repository delivers its own copy of the role.
        root = subprocess.check_output([Path(__file__).resolve().with_name("crew"), "root"], text=True,
                                       stderr=subprocess.DEVNULL, cwd=cwd if os.path.isdir(cwd) else None).rstrip("\n")
        print(harness, *recovery(harness, held, Path(root) / ".agents/skills/crew"), sep="\n")
    except (OSError, ValueError, subprocess.SubprocessError):
        return 1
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


def check_dispatch(dispatch):
    """Orca lets a worker open workers, so the rule that only an Architect opens a Driver is held here."""
    from models import cli  # The hooks run this file isolated from its folder.

    shown = subprocess.run([cli(), "orchestration", "worker-show", "--dispatch", dispatch, "--full", "--json"],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    try:
        found = json.loads(shown.stdout)["result"]["dispatch"]
        depth = found["depth"]
    except (ValueError, KeyError, TypeError):
        raise Unusable(f"Orca did not show dispatch {dispatch}: {(shown.stderr or shown.stdout).strip()}") from None
    if depth != 1:
        raise Unusable(f"dispatch {dispatch} is at depth {depth}, and only an Architect opens a Driver, at depth 1")
    # A worker in a terminal has no Orca session to compare.
    kind, _, assignee = (found.get("processIncarnation") or "").partition(":")
    own = os.environ.get("ORCA_AGENT_SESSION_ID")
    if kind == "structured" and own and assignee != own:
        raise Unusable(f"dispatch {dispatch} belongs to Orca session {assignee}, and this is {own}")


def show_held(held):
    print(f"Role file: {SKILL}/{held.role}.md")
    if held.mission:
        print(f"Mission: {held.mission}" + ("" if Path(held.mission).is_file() else " (missing)"))
    else:
        print(f"Mission: none recorded ({SKILL}/mission.md says what to do)")
    if held.dispatch:
        print(f"Dispatch: {held.dispatch}")


def set_role(harness, sid, role, mission, dispatch):
    if (role == "driver") != bool(dispatch):
        raise Unusable("a driver needs --dispatch, and an architect has none")
    if role == "driver" and not mission:
        raise Unusable("a driver needs --mission, the brief it was given")
    if mission:
        mission = os.path.abspath(mission)
        if not os.path.isfile(mission):
            raise Unusable(f"no mission file at {mission}")
    elif sid and (before := held_by(harness, sid)) and before.role == role:
        mission = before.mission
    if role == "driver":
        check_dispatch(dispatch)
    held = Held(role, mission, dispatch)
    if sid:
        lines = [role, *(f"{name} {value}" for name, value in (("mission", mission), ("dispatch", dispatch)) if value)]
        save(marker(harness, sid), "\n".join(lines) + "\n")
    print(f"Role set: {role} ({harness}{f' {sid}' if sid else ''})")
    show_held(held)
    if harness == GENERIC:
        print("Host guide: none (no host hooks installed; keep state in artifacts on disk)")
    else:
        # On macOS a claude.md also answers as CLAUDE.md, which Claude Code loads by itself.
        print(f"Host guide: {SKILL}/hosts/{'claude-code' if harness == 'claude' else harness}.md")


def show_role(harness, sid):
    if harness == GENERIC:
        print(f"Role not tracked ({GENERIC}: no host hooks installed)")
    elif held := held_by(harness, sid):
        print(f"Role active: {held.role} ({harness} {sid})")
        show_held(held)
    else:
        print(f"Role not set ({harness} {sid})")


def clear_role(harness, sid):
    if harness == GENERIC:
        print(f"Nothing to clear ({GENERIC}: no host hooks installed)")
        return
    marker(harness, sid).unlink(missing_ok=True)
    print(f"Role cleared ({harness} {sid})")


def main(args):
    if args == ["home"]:
        print(crew_home())
        return 0
    if args[:1] == ["restore"] and len(args) == 3:
        return restore(*args[1:])

    import argparse

    parser = argparse.ArgumentParser(prog="crew role", usage=__doc__.split("\n\n")[1].strip(), allow_abbrev=False)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("set", "status", "clear"):
        command = commands.add_parser(name, prog=f"crew role {name}", allow_abbrev=False)
        if name == "set":
            command.add_argument("role", choices=ROLES)
            command.add_argument("--mission", metavar="FILE")
            command.add_argument("--dispatch", metavar="ID")
        named = command.add_mutually_exclusive_group()
        named.add_argument("--agent", choices=[*HARNESSES, GENERIC])
        named.add_argument("--session", nargs=2, metavar=("HARNESS", "ID"))
    given = parser.parse_args(args)
    try:
        harness, sid = find_session(given.agent, given.session)
        if given.command == "set":
            set_role(harness, sid, given.role, given.mission, given.dispatch)
        elif given.command == "status":
            show_role(harness, sid)
        else:
            clear_role(harness, sid)
    except (Unusable, OSError, UnicodeError, subprocess.SubprocessError) as err:
        print(f"crew role: {err}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
