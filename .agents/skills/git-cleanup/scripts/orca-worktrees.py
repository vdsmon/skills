"""List paths protected from removal by local Orca workspaces."""
import json
import os
import subprocess
import sys
from pathlib import Path


def protected_paths():
    orca = os.environ.get("ORCA_CLI_COMMAND") or "orca"
    command = [orca, "worktree", "list", "--environment", "local", "--limit", "10000", "--json"]
    reply = json.loads(subprocess.check_output(command, stderr=subprocess.PIPE))
    result = reply["result"]
    if result["truncated"] is not False:
        sys.exit("the Orca worktree list was cut short")
    if reply["ok"] is not True or "local" not in result["hostScope"]["hostIds"] or not isinstance(result["worktrees"], list):
        sys.exit("incomplete local Orca worktree inventory")
    paths = set()
    for worktree in result["worktrees"]:
        if worktree["hostId"] != "local":
            continue
        path = Path(worktree["path"])
        if not path.is_absolute():
            sys.exit("missing absolute Orca worktree path")
        # Removing a checkout also removes workspaces nested inside its ignored directories.
        path = path.resolve()
        paths.add(path)
        paths.update(path.parents)
    return paths


if __name__ == "__main__":
    try:
        paths = protected_paths()
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
    if sys.argv[1:]:
        print("yes" if Path(sys.argv[1]) in paths else "no")
    else:
        for path in sorted(paths):
            print(path)
