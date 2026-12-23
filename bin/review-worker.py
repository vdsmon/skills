"""Start a snapshot review as an Orca worker, and later collect the worker's own report.

Nothing here waits: Orca wakes the coordinator when the reviewer reports, as its orchestration guide says,
and only then does the coordinator collect. One look at the dispatch decides: an answer, a reviewer out of
usage (stopped here, so the next family can start), a lost reviewer, or still reading."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys

from models import choose, cli, model_agent
from roles import Unusable, find_session

# Each reader's tier and preferred effort.
READERS = {"codex": ("astra", "high"), "claude": ("opus", "xhigh"), "antigravity": ("neon", "high")}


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


def own_session():
    """The harness session this shell runs in, as "<harness> <id>", or "" when it names none or more than one."""
    try:
        harness, sid = find_session(None, None)
    except Unusable:
        return ""
    return f"{harness} {sid}" if sid else ""


def own_address():
    """Where Orca wakes this shell's session: "chat", a terminal handle, or "" when the shell cannot tell."""
    return "chat" if os.environ.get("ORCA_AGENT_SESSION_ID") else os.environ.get("ORCA_TERMINAL_HANDLE", "")


def resolve_caller(asked, folder=""):
    """The session a command runs in and the address it acts from, one per line. The address is the --from it was given,
    where "self" asks for this shell's own. Without one, only a known session may act, and in <folder> only the one that
    holds the review: from this shell's own address, else from the one it recorded there."""
    session = own_session()
    if asked:
        address = own_address() if asked == "self" else asked
    else:
        holder, recorded, held = session, "", ""
        if folder:
            record = Path(folder, "caller")
            holder, _, recorded = record.read_text().rstrip("\n").partition("\n") if record.is_file() else ("", "", "")
            held = f"this review is held by {holder or 'no known session'}, and "
        if not session or session != holder:
            raise ValueError(f"{held}this shell runs in {session or 'no known session'}. To act from here, pass --from self, "
                             "or --from <your terminal handle> in a background Claude session")
        address = own_address() or recorded
    if not address:
        raise ValueError("pass --from <your terminal handle>: this shell cannot tell where Orca should wake it. Find "
                         "yours with orca terminal list --worktree current --json")
    return f"{session}\n{address}"


def caller():
    """The --from a send needs. Orca knows a chat without it."""
    address = os.environ["CREW_REVIEW_ADDRESS"]
    return [] if address == "chat" else ["--from", address]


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


# Exit codes crew review reads: an answer (or a started reviewer), still reading. 3 is a reviewer out of usage.
DONE, READING = 0, 5


def look(dispatch, run):
    """One look at the dispatch: (worker, assignee) once it settled, or READING. A reviewer out of usage is
    stopped and raises WorkerQuotaReached; a lost or stopped one raises, since only a person can tell whether
    it still works."""
    info = orca("orchestration", "worker-show", "--dispatch", dispatch, "--full")
    worker = info["worker"]
    if worker["state"] in {"succeeded", "failed"}:
        return worker, info["dispatch"]["assigneeHandle"]
    if quota_escalation(dispatch, run):
        # Orca can resume a quota-limited chat. Fence this attempt before switching families.
        stopped = orca("orchestration", "worker-stop", "--dispatch", dispatch)
        if stopped["state"] == "stopped":
            raise WorkerQuotaReached(f"{dispatch} reached its usage limit and was stopped")
        if stopped["alreadySettled"] and stopped["state"] in {"succeeded", "failed"}:
            return look(dispatch, run)
        raise ValueError(f"inspect {dispatch} before retrying: {stopped}")
    liveness = ((info.get("projection") or {}).get("liveness") or {}).get("verdict")
    if liveness in {"lost", "exited"} or worker["state"] in {"stopped", "abandoned"}:
        raise ValueError(f"inspect {dispatch} before retrying: {liveness or worker['state']}")
    return READING


def reader(family):
    """(model, the agent of the family that made it, effort) for a reader, each "" when unknown or not needed."""
    model = os.environ.get(f"REVIEW_{family.upper()}_MODEL")
    if family == "codex":
        model = os.environ.get("REVIEW_MODEL") or model
    model, effort = choose(family, *READERS[family], model, os.environ.get(f"REVIEW_{family.upper()}_EFFORT"))
    return model, model_agent(model) or "", effort


def start(family, folder, log, model, effort):
    spec = log.with_suffix(".md")
    receipt = log.with_suffix(".receipt")
    kind = folder.name.split("-")[0]
    if kind == "premortem":
        brief = (
            f"Review the framing in {folder}/framing.md and inspect the primary artifacts it points to "
            "(code, notebooks, run outputs) read-only. Leave all files untouched. "
            f"This review's own files are in {folder}. "
            "Return the full critique as the body of worker_done. "
        )
    else:
        brief = (
            f"Review the snapshot in {folder}. Resolve all relative paths below inside that folder. "
            "Read only the supplied artifacts. Leave the checkout and the snapshot untouched. "
            "Return the full review as the body of worker_done, including all blockers and notes. "
        )
    spec.write_text(
        brief + f"Make its subject: Review done, run crew review collect {folder}\n\n" + sys.stdin.read()
    )
    options = ["--model", model, *(["--effort", effort] if effort else [])]
    started = orca(
        "orchestration", "worker-start", "--spec-file", str(spec),
        "--task-title", f"Crew {kind} review", "--worktree", "current",
        "--agent", family, *options, *caller(), receipt=receipt,
    )
    print(started["dispatchId"], started["taskId"], started["runId"])
    print(f"Orca review {started['dispatchId']} on {started['runId']}. Receipt: {receipt}", file=sys.stderr)
    return DONE


def collect(family, answer, dispatch, task, run):
    seen = look(dispatch, run)
    if seen == READING:
        return READING
    worker, assignee = seen
    tasks = orca("orchestration", "task-list", "--run", run, "--full", *caller())["tasks"]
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
        command, *rest = sys.argv[1:]
        if command == "installed":
            for agent in orca("agent", "installed")["agents"]:
                print(agent["id"])
        elif command == "caller":
            print(resolve_caller(*rest))
        elif command == "reader":
            print(*reader(*rest), sep="\n")
        elif command == "start":
            family, folder, log, model, effort = rest
            sys.exit(start(family, Path(folder), Path(log), model, effort))
        elif command == "collect":
            family, answer, dispatch, task, run = rest
            sys.exit(collect(family, Path(answer), dispatch, task, run))
        else:
            raise ValueError(f"unknown command {command}")
    except WorkerQuotaReached as error:
        print(error, file=sys.stderr)
        sys.exit(3)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        print(f"Orca review: {error}", file=sys.stderr)
        sys.exit(4)
