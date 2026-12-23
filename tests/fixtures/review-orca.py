#!/usr/bin/env python3
"""A local Orca host for review.sh tests. No provider is launched."""
import json
import os
from pathlib import Path
import sys

args = sys.argv[1:]


def option(name):
    return args[args.index(name) + 1]


# Orca checks the caller's pane beside --from, so an inherited one is refused.
if os.getenv("ORCA_PANE_KEY") == "inherited":
    sys.exit("consumer_fenced")
root = Path(os.environ["FAKE_ARGS"])
assert option("--environment") == "local"
MODELS = """{"claude": {"claude-opus-7-9": "high xhigh", "claude-opus-7-10": "high xhigh"},
             "codex": {"gpt-8-astra": "high xhigh"}, "antigravity": {"gemini-9-neon": "high"}}"""
if args[:2] == ["agent", "installed"]:
    result = {"agents": [{"id": name} for name in os.getenv("FAKE_INSTALLED", "codex claude antigravity").split()]}
elif args[:2] == ["agent", "models"]:
    result = [{"agent": agent, "models": [{"id": name, "efforts": [{"value": effort} for effort in efforts.split()]}
                                          for name, efforts in listed.items()]}
              for agent, listed in json.loads(os.getenv("FAKE_MODELS", MODELS)).items()]
elif args[:2] == ["orchestration", "worker-start"]:
    call = root / str(len(list(root.iterdir())) + 1)
    call.mkdir()
    family = option("--agent")
    (call / "who").write_text(family)
    (call / "spec").write_text(Path(option("--spec-file")).read_text())
    (call / "args").write_text("\n".join(args))
    assert option("--worktree") == "current"
    result = {"dispatchId": call.name, "taskId": call.name, "runId": "r1", "state": "ready", "terminal": "worker-" + call.name}
else:
    call = root / str(len(list(root.iterdir())))
    family = (call / "who").read_text()
    mode = os.getenv("FAKE_" + family.upper(), "ok")
    success = mode in {"ok", "empty", "wrong-sender"}
    if args[:2] == ["orchestration", "worker-show"]:
        assert option("--dispatch") == call.name and "--full" in args
        result = {"worker": {"state": "succeeded" if success else "failed"}, "dispatch": {"assigneeHandle": "worker-" + call.name}}
        if mode in {"usage", "uncertain-stop"}:
            result = {"worker": {"state": "ready", "stage": "input_accepted"}}
        if mode == "launch-quota":
            result["worker"]["lastError"] = "usage limit reached"
        if mode == "reading":
            result = {"worker": {"state": "ready", "stage": "input_accepted"}, "dispatch": {"assigneeHandle": "worker-" + call.name}}
        if mode == "lost":
            result = {"worker": {"state": "ready"}, "projection": {"liveness": {"verdict": "lost"}}}
    elif args[:2] == ["orchestration", "inbox"]:
        assert option("--run") == "r1" and "--full" in args
        target = call.name if mode in {"usage", "uncertain-stop"} else "other-dispatch"
        # Orca 1.4.287 emits this escalation while the worker is still assigned.
        # https://github.com/stablyai/orca/blob/v1.4.287/src/main/runtime/orchestration/workers/turn-stops/chat-worker-exit-reporting.test.ts
        facts = {"dispatchId": target, "failureKind": "usageLimitReached", "orcaContinues": True}
        result = {"messages": [{"type": "escalation", "payload": json.dumps(facts)}]}
    elif args[:2] == ["orchestration", "worker-stop"]:
        assert option("--dispatch") == call.name and mode in {"usage", "uncertain-stop"}
        if mode == "uncertain-stop":
            sys.exit("stop_unknown")
        (call / "fenced").touch()
        result = {"dispatchId": call.name, "state": "stopped", "alreadySettled": False}
    elif args[:2] == ["orchestration", "task-list"]:
        assert option("--run") == "r1" and "--full" in args
        (call / "collected-by").write_text(option("--from") if "--from" in args else "chat")
        outcome = "succeeded" if success else "failed"
        replies = {"fail": "500 Internal Server Error", "empty": ""}
        body = replies.get(mode, "The review.\nIt quotes hit your limit as a finding.\nEnd of review.")
        sender = "another-worker" if mode == "wrong-sender" else "worker-" + call.name
        report = json.dumps({"outcome": outcome, "body": body, "provenance": "worker_report", "reportedBy": sender})
        result = {"tasks": [{"id": "unrelated", "result": "invalid"}, {"id": call.name, "result": None if mode == "launch-quota" else report}]}
    else:
        sys.exit("unexpected Orca command: " + repr(args))
print(json.dumps({"ok": True, "result": result}))
