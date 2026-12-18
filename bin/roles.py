"""One explicit crew role per host session. Hooks and checkpoints use the same reader."""

import os
import re
import sys
from pathlib import Path
from uuid import uuid4

SKILLS = {"chief": "chief-engineer", "lab": "lab-lead"}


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


def marker(agent, sid):
    return crew_home() / "roles" / f"{agent}-{sid}"


def select(agent, sid, role, binding=""):
    path = marker(agent, sid)
    save(path, role + "\n" + binding)
    # Older launchers must not restore a superseded role.
    for directory in ("chiefs", "labs"):
        legacy = crew_home() / directory / path.name
        try:
            legacy.unlink(missing_ok=True)
        except OSError as err:
            print(f"Ignoring obsolete marker {legacy}: {err}", file=sys.stderr)
    return path


def read(agent, sid):
    """An ambiguous legacy pair has no reliable ordering. Wait for an explicit choice."""
    path = marker(agent, sid)
    try:
        text = path.read_text()
    except FileNotFoundError:
        old = [role for role in SKILLS if (crew_home() / (role + "s") / path.name).is_file()]
        if len(old) != 1:
            return None, ""
        thread = crew_home() / "lab-compact" / "threads" / sid
        if agent == "codex" and old[0] == "lab" and thread.is_file():
            return "lab", thread.read_text()
        return old[0], ""
    role, _, binding = text.partition("\n")
    if role not in SKILLS or (role != "lab" and binding):
        return None, ""
    return role, binding


if __name__ == "__main__":
    sid = sys.argv[1]
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*", sid):
        sys.exit(1)
    try:
        matches = [(agent, SKILLS[role]) for agent in ("claude", "codex", "antigravity")
                   if (role := read(agent, sid)[0])]
    except (OSError, UnicodeError):
        sys.exit(1)
    if len(matches) != 1:
        sys.exit(1)
    print(*matches[0])
