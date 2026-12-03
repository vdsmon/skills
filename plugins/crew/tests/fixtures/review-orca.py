#!/usr/bin/env python3
"""A local Orca host for review.sh tests. No provider is launched."""
import json
import os
from pathlib import Path
import sys

args = sys.argv[1:]


def option(name):
    return args[args.index(name) + 1]


root = Path(os.environ["FAKE_ARGS"])
assert option("--environment") == "local"
if args[:2] == ["agent", "installed"]:
    result = {"agents": [{"id": name} for name in os.getenv("FAKE_INSTALLED", "codex claude antigravity").split()]}
elif args[:2] == ["orchestration", "worker-start"]:
    call = root / str(len(list(root.iterdir())) + 1)
    call.mkdir()
    family = option("--agent")
    (call / "who").write_text(family)
    (call / "spec").write_text(Path(option("--spec-file")).read_text())
    for index, arg in enumerate(args, 1):
        (call / f"{index:02d}").write_text(arg)
    assert option("--worktree") == "current"
    assert sys.stdin.read() == ""
    result = {"dispatchId": call.name, "taskId": call.name, "runId": "r1", "state": "ready", "terminal": "worker-" + call.name}
else:
    call = root / str(len(list(root.iterdir())))
    family = (call / "who").read_text()
    mode = os.getenv("FAKE_" + family.upper(), "ok")
    success = mode in {"ok", "short", "empty", "wrong-sender"}
    if args[:2] == ["orchestration", "worker-show"]:
        assert option("--dispatch") == call.name and "--full" in args
        result = {"worker": {"state": "succeeded" if success else "failed"}, "dispatch": {"assigneeHandle": "worker-" + call.name}}
        if mode == "lost":
            result = {"worker": {"state": "ready"}, "projection": {"liveness": {"verdict": "lost"}}}
    elif args[:2] == ["orchestration", "task-list"]:
        assert option("--run") == "r1" and "--full" in args
        outcome = "succeeded" if success else "failed"
        quota = {"claude": "You've hit your monthly spend limit", "codex": "usage limit reached", "antigravity": "quota exhausted"}
        replies = {
            "usage": quota[family],
            "fail": "500 Internal Server Error",
            "crash": "unexpected exit",
            "empty": "",
            "short": "No blockers.",
        }
        body = replies.get(mode, "The review.\nIt quotes hit your limit as a finding.\nEnd of review.")
        sender = "another-worker" if mode == "wrong-sender" else "worker-" + call.name
        report = json.dumps({"outcome": outcome, "body": body, "provenance": "worker_report", "reportedBy": sender})
        result = {"tasks": [{"id": "unrelated", "result": "invalid"}, {"id": call.name, "result": report}]}
    else:
        sys.exit("unexpected Orca command: " + repr(args))
print(json.dumps({"ok": True, "result": result}))
