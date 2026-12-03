"""Dispatch a snapshot review to Orca and collect the worker's own report."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time


def cli():
    if os.environ.get("ORCA_CLI_COMMAND"):
        return os.environ["ORCA_CLI_COMMAND"]
    if os.environ.get("ORCA_DEV_REPO_ROOT"):
        return "orca-dev"
    if sys.platform.startswith("linux") and not os.environ.get("ORCA_TERMINAL_HANDLE"):
        return "orca-ide"
    return "orca"


def orca(*args, receipt=None):
    proc = subprocess.run(
        [cli(), *args, "--environment", "local", "--json"],
        stdin=subprocess.DEVNULL, capture_output=True, text=True,
    )
    if receipt:
        receipt.write_text(proc.stdout + proc.stderr)
    if proc.returncode:
        raise ValueError(proc.stdout + proc.stderr)
    response = json.loads(proc.stdout)
    if not response["ok"]:
        raise ValueError(response.get("error", response))
    return response["result"]


def caller():
    if os.environ.get("ORCA_AGENT_SESSION_ID"):
        return []
    handle = os.environ.get("ORCA_TERMINAL_HANDLE")
    if not handle:
        family = "codex"
        if os.environ.get("ANTIGRAVITY_CONVERSATION_ID"):
            family = "antigravity"
        elif os.environ.get("CLAUDE_CODE_SESSION_ID") and not os.environ.get("CODEX_THREAD_ID"):
            family = "claude"
        helper = Path(__file__).with_name("orca-handle.sh")
        handle = subprocess.check_output([helper, "--agent", family], text=True).strip()
    return ["--from", handle]


def failed_review(family, message):
    print(message, file=sys.stderr)
    quota = {
        "codex": r"usage limit|usage_limit_reached|usage_not_included|quota exceeded|insufficient_quota|upgrade to plus",
        "claude": r"you've hit your (?:[a-z]+ )*limit|usage limit reached|out of extra usage",
        "antigravity": r"exhausted your quota|quota exhausted|resource_exhausted|prepaid balance is insufficient|out of credits",
    }
    return 3 if re.search(quota[family], message, re.I) else 4


class WorkerQuotaReached(Exception):
    pass


def quota_escalation(dispatch, run):
    messages = orca("orchestration", "inbox", "--run", run, "--full", "--limit", "100")["messages"]
    for message in messages:
        if message["type"] != "escalation" or not message.get("payload"):
            continue
        facts = json.loads(message["payload"])
        if isinstance(facts, dict) and facts.get("dispatchId") == dispatch and facts.get("failureKind") == "usageLimitReached":
            return True
    return False


def wait_for_report(dispatch, run):
    last_progress = time.monotonic()
    previous = None
    # Background collectors must leave coordinator mail for its recipient.
    while True:
        info = orca("orchestration", "worker-show", "--dispatch", dispatch, "--full")
        worker = info["worker"]
        if worker["state"] in {"succeeded", "failed"}:
            return worker, info["dispatch"]["assigneeHandle"]
        projection = info.get("projection") or {}
        liveness = (projection.get("liveness") or {}).get("verdict")
        waiting = (info.get("observation") or {}).get("agentWait")
        if quota_escalation(dispatch, run):
            # Orca can resume a quota-limited chat. Fence this attempt before switching families.
            stopped = orca("orchestration", "worker-stop", "--dispatch", dispatch)
            if stopped["state"] == "stopped":
                raise WorkerQuotaReached(f"{dispatch} reached its usage limit and was stopped")
            if stopped["alreadySettled"] and stopped["state"] in {"succeeded", "failed"}:
                continue
            raise ValueError(f"inspect {dispatch} before retrying: {stopped}")
        if liveness in {"lost", "exited"} or worker["state"] in {"stopped", "abandoned"}:
            raise ValueError(f"inspect {dispatch} before retrying: {liveness or worker['state']}")
        observation = (
            worker["state"], worker["stage"], (info.get("dispatch") or {}).get("progressUpdatedAt"),
            (projection.get("evidence") or {}).get("lastObservedAt"),
        )
        if waiting or observation != previous:
            last_progress = time.monotonic()
            previous = observation
        if time.monotonic() - last_progress > 30 * 60:
            raise ValueError(f"no observed progress for 30 minutes; inspect {dispatch} before retrying")
        time.sleep(5)


def review(family, folder, answer, log, model):
    spec = log.with_suffix(".md")
    receipt = log.with_suffix(".receipt")
    spec.write_text(
        f"Review the snapshot in {folder}. Resolve all relative paths below inside that folder. "
        "Read only the supplied artifacts. Leave the checkout and the snapshot untouched. "
        "Return the full review as the body of worker_done, including all blockers and notes. "
        f"Name {answer} in the subject so the coordinator opens the saved answer before acting.\n\n"
        + sys.stdin.read()
    )
    identity = caller()
    options = []
    if model:
        effort = "xhigh" if family == "claude" else "high"
        options = ["--model", model, "--effort", effort]
    start = orca(
        "orchestration", "worker-start", "--spec-file", str(spec),
        "--task-title", f"Crew {folder.name.split('-')[0]} review", "--worktree", "current",
        "--agent", family, *options, *identity, receipt=receipt,
    )
    dispatch, task, run = start["dispatchId"], start["taskId"], start["runId"]
    print(f"Orca review {dispatch} on {run}. Receipt: {receipt}", file=sys.stderr, flush=True)
    worker, assignee = wait_for_report(dispatch, run)
    tasks = orca("orchestration", "task-list", "--run", run, "--full", *identity)["tasks"]
    result = next((row["result"] for row in tasks if row["id"] == task), None)
    if not result and worker["state"] == "failed" and worker.get("lastError"):
        return failed_review(family, worker["lastError"])
    if not result:
        raise ValueError(f"no completion report for {dispatch} ({worker['state']})")
    report = json.loads(result)
    body = report["body"]
    if worker["state"] == "failed" or report["outcome"] != "succeeded":
        return failed_review(family, body)
    if report["provenance"] != "worker_report" or report["reportedBy"] != assignee:
        raise ValueError(f"the recorded answer did not come from the reviewer {dispatch}")
    if not body.strip():
        raise ValueError(f"empty report for {dispatch}")
    answer.write_text(body if body.endswith("\n") else body + "\n")
    return 0


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["installed"]:
            for agent in orca("agent", "installed")["agents"]:
                print(agent["id"])
        else:
            family, folder, answer, log, model = sys.argv[1:]
            sys.exit(review(family, Path(folder), Path(answer), Path(log), model))
    except WorkerQuotaReached as error:
        print(error, file=sys.stderr)
        sys.exit(3)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        print(f"Orca review: {error}", file=sys.stderr)
        sys.exit(4)
