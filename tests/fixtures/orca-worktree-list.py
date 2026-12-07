#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

assert sys.argv[1:] == ["worktree", "list", "--environment", "local", "--limit", "10000", "--json"]
mode = os.environ.get("FAKE_ORCA")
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
