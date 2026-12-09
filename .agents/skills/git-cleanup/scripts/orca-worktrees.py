"""List paths protected from removal by local Orca workspaces.

With a path argument, say what Orca holds there: `no`, `contains` (a workspace nested
inside it, or several entries at the path), or `id:<repoId>::<path>`, the selector of the
one local workspace that is exactly that path."""
import json
import os
import subprocess
import sys
from pathlib import Path


def local_worktrees():
    orca = os.environ.get("ORCA_CLI_COMMAND") or "orca"
    command = [orca, "worktree", "list", "--environment", "local", "--limit", "10000", "--json"]
    reply = json.loads(subprocess.check_output(command, stderr=subprocess.PIPE))
    result = reply["result"]
    if result["truncated"] is not False:
        sys.exit("the Orca worktree list was cut short")
    if reply["ok"] is not True or "local" not in result["hostScope"]["hostIds"] or not isinstance(result["worktrees"], list):
        sys.exit("incomplete local Orca worktree inventory")
    worktrees = []
    for worktree in result["worktrees"]:
        if worktree["hostId"] != "local":
            continue
        path = Path(worktree["path"])
        if not path.is_absolute():
            sys.exit("missing absolute Orca worktree path")
        worktrees.append((path.resolve(), worktree["id"]))
    return worktrees


def protected_paths(worktrees):
    paths = set()
    for path, _ in worktrees:
        # Removing a checkout also removes workspaces nested inside its ignored directories.
        paths.add(path)
        paths.update(path.parents)
    return paths


def holding(target, worktrees):
    ids = [worktree_id for path, worktree_id in worktrees if path == target]
    nested = any(target in path.parents for path, _ in worktrees)
    if len(ids) == 1 and not nested:
        return "id:" + ids[0]
    return "contains" if ids or nested else "no"


if __name__ == "__main__":
    try:
        worktrees = local_worktrees()
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
    if sys.argv[1:]:
        print(holding(Path(sys.argv[1]), worktrees))
    else:
        for path in sorted(protected_paths(worktrees)):
            print(path)
