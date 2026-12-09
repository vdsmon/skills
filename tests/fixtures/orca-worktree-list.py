#!/usr/bin/env python3
import json
import os
import subprocess
import sys
from pathlib import Path

mode = os.environ.get("FAKE_ORCA")
if sys.argv[1:3] == ["worktree", "rm"]:
    # Removes the worktree as Orca does; FAKE_ORCA=keep-branch keeps the branch, as Orca does
    # when it cannot prove the branch merged into its own base.
    with open(os.environ["ORCA_TEST_CALLS"], "a") as calls:
        calls.write(" ".join(sys.argv[1:]) + "\n")
    path = sys.argv[sys.argv.index("--worktree") + 1].split("::", 1)[1]
    main = os.environ["ORCA_TEST_MAIN"]
    branch = subprocess.check_output(["git", "-C", path, "branch", "--show-current"], text=True).strip()
    subprocess.check_call(["git", "-C", main, "worktree", "remove", path])
    if "--delete-branch" in sys.argv and mode != "keep-branch":
        subprocess.check_call(["git", "-C", main, "branch", "-q", "-D", branch])
    sys.exit()

assert sys.argv[1:] == ["worktree", "list", "--environment", "local", "--limit", "10000", "--json"]
if mode == "down":
    sys.exit("runtime_unavailable")

fixture = Path(__file__).with_name("orca-worktrees.json").read_text()
for name in ("MAIN", "MANAGED", "PARENT"):
    fixture = fixture.replace(f"@{name}@", os.environ[f"ORCA_TEST_{name}"])
reply = json.loads(fixture)
result = reply["result"]
if mode == "cut":
    result["truncated"] = True
elif mode == "incomplete":
    result["hostScope"]["hostIds"] = ["remote"]
elif mode == "remote":
    result["worktrees"][-1]["hostId"] = "remote"
print(json.dumps(reply))
