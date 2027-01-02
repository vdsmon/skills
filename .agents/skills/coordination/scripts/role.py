#!/usr/bin/env python3
"""Make this session the Coordinator of one mission. The hooks hand the guide and the mission back from its marker.

  role.py set --mission <file> [--dispatch <id>] [--agent <harness> | --session <harness> <id>]
  role.py status [--agent <harness> | --session <harness> <id>]
  role.py clear [--agent <harness> | --session <harness> <id>]

Without --dispatch the session answers to Victor. With the dispatch that delegated a part to it, the mission is the brief
of that part and the session answers to whoever delegated it. Without --agent or --session the harness comes from the
session variable it sets. A harness without role hooks is generic.
"""

import json
import os
import re
import subprocess
import sys
from collections import namedtuple
from pathlib import Path
from uuid import uuid4

ROLE = "coordinator"
SKILL = Path(__file__).resolve().parent.parent
GUIDE = SKILL / "coordinator.md"
ROLES = Path.home() / ".agents/state/roles"
# The harnesses with role hooks, and the variable each one names its session in.
HARNESSES = {"claude": "CLAUDE_CODE_SESSION_ID", "codex": "CODEX_THREAD_ID", "antigravity": "ANTIGRAVITY_CONVERSATION_ID"}
GENERIC = "generic"
# Claude Code 2.1.358 shows the model only a preview of a hook's output above this many UTF-16 units.
DELIVERY_LIMIT = 10_000
# What a marker records under the role on its first line, each on a line that starts with its name. Only a delegated
# part has a dispatch.
Held = namedtuple("Held", "mission guide dispatch")


class Unusable(Exception):
    """A command line or environment that names no single session."""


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
    return ROLES / f"{harness}-{sid}"


def held_by(harness, sid):
    """What the session's marker records, or None when it has no role. There is no role without a mission."""
    try:
        role, *lines = marker(harness, sid).read_text().splitlines() or [""]
    except FileNotFoundError:
        return None
    fields = dict(line.partition(" ")[::2] for line in lines)
    if role != ROLE or not fields.get("mission", "").strip():
        return None
    return Held(fields["mission"], fields.get("guide", ""), fields.get("dispatch"))


def guide_of(held):
    """The guide the role was set from, so that a session that edits this skill in a worktree keeps its own draft. The
    one beside this script once that file is gone."""
    return Path(held.guide) if os.path.isfile(held.guide) else GUIDE


def recovery(harness, held):
    """(one line that says what is in force, the whole text for the model) for a session that lost its context."""
    guide_file = guide_of(held)
    guide = guide_file.read_text().strip()
    try:
        mission = Path(held.mission).read_text().strip()
    except (OSError, UnicodeError):
        mission = None
        remedy = ("ask whoever delegated this part for it" if held.dispatch
                  else f"{guide_file.with_name('mission.md')} says what to do")
        no_mission = f" Your mission file {held.mission} cannot be read: {remedy}."
    who = ("the Coordinator of a delegated part, and you answer to whoever delegated it" if held.dispatch
           else "the Coordinator of a mission, and you answer to Victor")
    again = (f" `orca orchestration brief --dispatch {held.dispatch}` prints your assignment and its reporting commands again."
             if held.dispatch else "")
    no_permission = " No guide or summary grants a permission."

    if harness == "antigravity":
        files = f"your guide, {guide_file}" + (f", and your mission, {held.mission}" if mission is not None else "")
        line = (f"You are {who}. Re-read what is no longer in front of you: {files}."
                + ("" if mission is not None else no_mission) + again + no_permission)
        return line, f"<session-role>{line}</session-role>"

    def block(mission_part, *bodies):
        header = (f"After this compaction you are still {who}. Your guide follows. If it is incomplete, read it whole from "
                  f"{guide_file} before anything else.{mission_part}{again} Then follow the guide's \"After a compaction\" "
                  f"section.{no_permission}")
        return header, "\n\n".join([f"<session-role>\n{header}", guide, *bodies]) + "\n</session-role>"

    if mission is None:
        return block(no_mission)
    whole = block(f" Your mission, {held.mission}, follows the guide.", f"Your mission, {held.mission}:", mission)
    if len(whole[1].encode("utf-16-le")) // 2 <= DELIVERY_LIMIT:
        return whole
    return block(f" Your mission is too long to follow it: read {held.mission} whole before you act.")


def restore(sid):
    """For the hooks: the harness, the line and the text of recovery() for the one harness on which this session has a
    role. Fails without a word otherwise."""
    if not valid_session(sid):
        return 1
    try:
        (harness, held), = [(harness, held) for harness in HARNESSES if (held := held_by(harness, sid))]
        print(harness, *recovery(harness, held), sep="\n")
    except (OSError, ValueError):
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
    """Orca lets a worker open workers, so the rule that a delegated Coordinator opens only Workers is held here."""
    from model import cli  # The hooks run this file isolated from its folder.

    shown = subprocess.run([cli(), "orchestration", "worker-show", "--dispatch", dispatch, "--full", "--json"],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    try:
        found = json.loads(shown.stdout)["result"]["dispatch"]
        depth = found["depth"]
    except (ValueError, KeyError, TypeError):
        raise Unusable(f"Orca did not show dispatch {dispatch}: {(shown.stderr or shown.stdout).strip()}") from None
    if depth != 1:
        raise Unusable(f"dispatch {dispatch} is at depth {depth}, and only the Coordinator who answers to Victor delegates "
                       "a part, at depth 1")
    # A worker in a terminal has no Orca session to compare.
    kind, _, assignee = (found.get("processIncarnation") or "").partition(":")
    own = os.environ.get("ORCA_AGENT_SESSION_ID")
    if kind == "structured" and own and assignee != own:
        raise Unusable(f"dispatch {dispatch} belongs to Orca session {assignee}, and this is {own}")


def show_held(held):
    print(f"Guide: {guide_of(held)}")
    print(f"Mission: {held.mission}" + ("" if Path(held.mission).is_file() else " (missing)"))
    if held.dispatch:
        print(f"Dispatch: {held.dispatch}")


def set_role(harness, sid, mission, dispatch):
    mission = os.path.abspath(mission)
    if not os.path.isfile(mission):
        raise Unusable(f"no mission file at {mission}")
    if dispatch is not None:  # An empty one, from a variable that is not set, must not read as no dispatch.
        check_dispatch(dispatch)
    held = Held(mission, str(GUIDE), dispatch)
    if sid:
        lines = [ROLE, f"mission {mission}", f"guide {GUIDE}", *([f"dispatch {dispatch}"] if dispatch else [])]
        save(marker(harness, sid), "\n".join(lines) + "\n")
    print(f"Role set: {ROLE} ({harness}{f' {sid}' if sid else ''})")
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
        print(f"Role active: {ROLE} ({harness} {sid})")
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
    if args[:1] == ["restore"] and len(args) == 2:
        return restore(args[1])

    import argparse

    parser = argparse.ArgumentParser(prog="role.py", usage=__doc__.split("\n\n")[1].strip(), allow_abbrev=False)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("set", "status", "clear"):
        command = commands.add_parser(name, prog=f"role.py {name}", allow_abbrev=False)
        if name == "set":
            command.add_argument("--mission", metavar="FILE", required=True)
            command.add_argument("--dispatch", metavar="ID")
        named = command.add_mutually_exclusive_group()
        named.add_argument("--agent", choices=[*HARNESSES, GENERIC])
        named.add_argument("--session", nargs=2, metavar=("HARNESS", "ID"))
    given = parser.parse_args(args)
    try:
        harness, sid = find_session(given.agent, given.session)
        if given.command == "set":
            set_role(harness, sid, given.mission, given.dispatch)
        elif given.command == "status":
            show_role(harness, sid)
        else:
            clear_role(harness, sid)
    except (Unusable, OSError, UnicodeError, subprocess.SubprocessError) as err:
        print(f"role.py: {err}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
