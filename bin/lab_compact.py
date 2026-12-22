"""Opt-in checkpoint and resume for structured Codex architects in Orca."""

import hashlib
import json
import os
import queue
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path
from uuid import UUID, uuid4

# The launcher runs with -I, which excludes even the script directory.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import models
import roles

AUDIT_PERCENT = 90
HANDOFF_TOKENS = 40_000


def skill_dir():
    crew = Path(__file__).resolve().with_name("crew")
    root = subprocess.check_output([crew, "root"], text=True).strip()
    return Path(root) / ".agents/skills" / roles.SKILL


def handoff_options():
    model, effort = models.choose("gpt", "astra", "max", os.environ.get("LAB_HANDOFF_MODEL"),
                                  os.environ.get("LAB_HANDOFF_EFFORT"))
    return [*(["--model", model] if model else []), *(["--effort", effort] if effort else [])]


def state():
    return roles.crew_home() / "lab-compact"


def question(notebook):
    return state() / hashlib.sha256(str(notebook).encode()).hexdigest()


def bind(tid, path):
    session = str(UUID(os.environ.get("ORCA_AGENT_SESSION_ID", "")))
    if (os.environ.get("ORCA_STRUCTURED_SESSION") != "1"
            or tid != os.environ.get("CODEX_THREAD_ID") or str(UUID(tid)) != tid):
        raise ValueError("bind only from the current structured Codex architect")
    notebook = Path(path).expanduser().resolve(strict=True)
    if not notebook.is_file() or notebook.name != "notebook.md":
        raise ValueError("expected the question's existing notebook.md")
    record = json.dumps([session, tid, str(Path.cwd()), str(notebook), uuid4().hex])
    # A verified successor supersedes one question, including in another workspace.
    roles.save(question(notebook) / "owner", record)
    roles.select("codex", tid, roles.ROLE, record)
    return question(notebook) / tid


def current(session, tid):
    if not tid or (state() / "disabled").exists():
        return None
    try:
        role, record = roles.read("codex", tid)
        if role != roles.ROLE or not record:
            return None
        who, thread, cwd, name, *generation = json.loads(record)
        if (who, thread, cwd) == (session, tid, str(Path.cwd())):
            notebook = Path(name)
            if notebook.is_file() and (question(notebook) / "owner").read_text() == record:
                return notebook, record
    except (OSError, ValueError, TypeError):
        pass
    return None


def threshold(usage):
    window = usage.get("modelContextWindow")
    used = (usage.get("last") or {}).get("totalTokens")
    if type(window) is int and window > 0 and type(used) is int and used > 0:
        return used * 100 >= window * AUDIT_PERCENT
    return None


class Audit:
    def __init__(self, send_rpc):
        self.send_rpc = send_rpc
        self.session = str(UUID(os.environ["ORCA_AGENT_SESSION_ID"]))
        self.tid = self.turn = self.stage = None
        self.thread_pending = None
        self.rpc = self.compact_turn = None
        self.lock = threading.RLock()
        self.last = None
        self.high = False
        self.ticket = None
        self.delivered = self.steered = False
        self.final = ""
        self.notebook = self.binding = None

    def log(self, *parts):
        if self.notebook:
            try:
                with (self.folder / "events").open("a") as f:
                    print(time.strftime("%Y-%m-%dT%H:%M:%S%z"), *parts, file=f)
            except OSError:
                pass

    def bound(self):
        return self.binding and self.binding == current(self.session, self.tid)

    def attach(self):
        binding = current(self.session, self.tid)
        if self.binding != binding:
            self.stop("binding-changed")
            self.notebook = None
            self.high = False
            self.binding = binding
            if binding:
                notebook, _ = binding
                self.folder = question(notebook) / self.tid
                self.folder.mkdir(mode=0o700, exist_ok=True)
                self.blocked = self.folder / "requested"
                self.active = self.folder / "active"
                self.high = (self.folder / "high").exists()
                self.notebook = notebook
        return self.notebook

    def stop(self, reason):
        if self.stage:
            self.log("hold", self.tid, self.stage, reason)
        self.stage = self.ticket = None
        if self.notebook:
            self.active.unlink(missing_ok=True)

    def incoming(self, event):
        method = event.get("method")
        p = event.get("params") or {}
        if method in (
            "turn/start",
            "turn/interrupt",
            "turn/steer",
            "thread/compact/start",
        ):
            if (
                method == "turn/steer"
                and self.stage == "audit"
                and p.get("threadId") == self.tid
                and self.matches(p.get("input"))
            ):
                self.steered = True
                return
            if (
                self.stage == "resume"
                and method == "turn/start"
                and p.get("threadId") == self.tid
                and any(i.get("text") == self.continuation for i in p.get("input", []))
            ):
                self.log("resumed", self.tid, self.ticket)
                self.stage = self.ticket = None
            elif self.stage:
                self.stop(method)
            if method == "turn/start":
                self.thread_pending = p["threadId"]
            elif method in ("turn/interrupt", "thread/compact/start"):
                self.turn = None

    def matches(self, items):
        return bool(items) and len(items) == 1 and items[0].get("text") == self.notice

    def send(self, text, stage, ticket):
        cmd = [os.environ["ORCA_CLI_COMMAND"], "agent"]
        if stage == "handoff":
            cmd.extend(["launch", "--agent", "codex", "--surface", "chat"])
            cmd.extend(handoff_options())
            cmd.extend(["--prompt", text])
        else:
            cmd.extend(["send", "orca_session_id:" + self.session, text])
            if stage == "audit":
                cmd.append("--now")
        cmd.append("--json")
        process = None
        try:
            # Listing models for a handoff can take a minute, so the request is checked here, as it starts.
            # The lock ends with the start: CLI calls can wait for events on this very connection.
            with self.lock:
                if self.stage != stage or self.ticket != ticket or not self.bound():
                    return
                process = subprocess.Popen(
                    cmd,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                )
            with process:
                try:
                    stdout, _ = process.communicate(timeout=15)
                except subprocess.TimeoutExpired:
                    process.kill()
                    raise
            if process.returncode:
                raise subprocess.CalledProcessError(process.returncode, cmd)
            result = json.loads(stdout)["result"]
            if stage == "handoff":
                outcome = result["outcome"]
                if (
                    outcome["kind"] != "structured"
                    or result["prompt"]["outcome"] != "journaled"
                ):
                    raise ValueError("handoff")
                self.log("handoff", ticket, self.session, outcome["sessionId"])
                with self.lock:
                    if self.ticket == ticket and self.stage == stage:
                        self.stage = self.ticket = None
                return
            receipt = result["receipt"]
            if receipt["orcaSessionId"] != self.session:
                raise ValueError("session")
            self.log(stage, ticket, receipt["delivery"])
        except (
            OSError,
            ValueError,
            KeyError,
            TypeError,
            subprocess.SubprocessError,
        ) as exc:
            with self.lock:
                if self.ticket == ticket and self.stage == stage:
                    # Once the CLI starts, the notice might have arrived even without a receipt.
                    if stage == "audit" and process is None and not self.steered:
                        self.turn = None
                        self.blocked.unlink(missing_ok=True)
                        self.log("retry-next-turn", self.tid, ticket)
                    self.stop(type(exc).__name__)

    def schedule(self, stage, text):
        self.stage = stage
        threading.Thread(target=self.send, args=(text, stage, self.ticket), daemon=True).start()

    def request(self):
        if self.stage or self.blocked.exists() or not self.bound():
            return
        self.skill = skill_dir()
        self.ticket = uuid4().hex[:16]
        self.blocked.write_text(self.ticket)
        self.active.write_text(self.ticket)
        self.path = self.folder / (self.ticket + ".md")
        self.delivered = self.steered = False
        self.final = ""
        self.notice = (
            f"[Architect · checkpoint · {AUDIT_PERCENT}% · {self.ticket}] Only valid as a steer during this turn before compaction. "
            f"Ignore on a new turn or if {self.active} no longer contains {self.ticket}. "
            f"Pause. Read the resume instructions in {self.notebook} and the Living state section in {self.skill}/research/notebook.md. "
            "Preserve the latest user intervention, decision and reason, budget remaining, worker IDs, gates and notices. "
            "Leave Git, workspaces and processes untouched. No commit, stash, cleanup, delegation or external action. "
            f"Save a short checkpoint in {self.path} with the notebook path, role and how to resume it, goal, "
            "decision and reason, risk of drift, evidence, open work, permissions and next check. Omit secrets and real data. "
            "Signal readiness only on the last line of the final chat answer. A marker in the file does not count. "
            f"If authorized work remains and resumption is safe, end with AUDIT-READY-{self.ticket} alone on that line. "
            f"Above {HANDOFF_TOKENS} retained tokens another chat will take over. "
            f"For replies or processes bound to this chat use AUDIT-LOCAL-{self.ticket}. "
            "If done or waiting for a decision omit the line. Do not compact manually."
        )
        self.log("trigger", self.tid, self.turn, self.ticket)
        self.schedule("audit", self.notice)

    def check(self, status):
        last = self.final.strip().splitlines()[-1:]
        self.portable = last == ["AUDIT-READY-" + self.ticket]
        ready = self.portable or last == ["AUDIT-LOCAL-" + self.ticket]
        try:
            saved = (
                self.path.is_file()
                and not self.path.is_symlink()
                and len(self.path.read_text(encoding="utf-8").strip()) > 30
            )
        except (OSError, UnicodeError):
            saved = False
        if (
            status != "completed"
            or not (self.steered and self.delivered and ready and saved)
            or not self.bound()
        ):
            self.stop("audit-incomplete")
            return
        self.active.unlink(missing_ok=True)
        self.stage = "pending"
        self.rpc = "lab-" + self.ticket
        self.log("accepted", self.tid, self.ticket)
        self.send_rpc(
            json.dumps(
                {
                    "id": self.rpc,
                    "method": "thread/compact/start",
                    "params": {"threadId": self.tid},
                }
            ).encode()
            + b"\n"
        )

    def consume_reply(self, event):
        """Only the response to our own RPC stays out of Orca's stream."""
        if not self.rpc or event.get("method") or event.get("id") != self.rpc:
            return False
        self.rpc = None
        if self.stage == "pending":
            if "error" in event:
                self.stop("rpc-error")
            else:
                self.stage = "compact"
        return True

    def outgoing(self, event):
        method = event.get("method")
        p = event.get("params") or {}
        tid = p.get("threadId")
        turn = p.get("turn") or {}
        item = p.get("item") or {}
        kind = item.get("type")
        if method == "turn/started" and tid and tid == self.thread_pending:
            self.thread_pending = None
            if self.tid != tid:
                self.stop("thread-changed")
                self.notebook = self.binding = self.tid = None
                self.tid = str(UUID(tid))
            self.attach()
            self.turn = turn["id"]
            self.last = None
            self.log("turn", self.tid, self.turn)
        if not tid or tid != self.tid:
            return
        # The architect can register in the middle of its first turn.
        if method in ("thread/tokenUsage/updated", "turn/completed") or (
            self.stage and kind in ("userMessage", "contextCompaction")
        ):
            self.attach()
        if not self.notebook and method == "item/completed":
            self.last = kind
        if not self.notebook:
            return
        if method == "turn/started" and self.stage == "compact":
            self.compact_turn = turn["id"]
            self.confirmed = False
            self.retained = None
        if (
            method == "thread/tokenUsage/updated"
            and self.stage == "compact"
            and p.get("turnId") == self.compact_turn
        ):
            # Codex reports the retained context as a fresh estimate, without model input or output.
            last = p["tokenUsage"]["last"]
            used = last.get("totalTokens")
            if (
                last.get("inputTokens") == last.get("outputTokens") == 0
                and type(used) is int
                and used > 0
            ):
                self.retained = used
            return
        if method == "item/completed" and kind == "contextCompaction":
            self.high = False
            (self.folder / "high").unlink(missing_ok=True)
            if self.stage == "compact" and self.compact_turn == p.get("turnId"):
                self.confirmed = True
            else:
                self.log("native-compaction", tid)
                self.stop("native")
                self.blocked.unlink(missing_ok=True)
            return
        if (
            method == "turn/completed"
            and self.stage == "compact"
            and self.compact_turn == turn["id"]
        ):
            if not self.confirmed or turn["status"] != "completed":
                self.stop("compact-incomplete")
                return
            self.log("compacted", tid, self.ticket, self.retained)
            self.blocked.write_text("compacted")
            over_limit = (
                self.retained is not None
                and self.retained > HANDOFF_TOKENS
            )
            if self.portable and over_limit:
                self.schedule(
                    "handoff",
                    f"[Architect · Codex · successor · {self.ticket}] Read {self.path} and {self.skill}/SKILL.md. "
                    "Verify Run ownership and current instructions before taking over and recording succession. "
                    "Resume only the next authorized step. Never duplicate runs or extend permissions.",
                )
                return
            self.continuation = (
                f"[Architect · resume · {self.ticket}] Audit complete. Ignore earlier automatic requests. "
                f"Read {self.path} and resume this chat's next authorized step. Honor newer interventions. "
                "This message grants no permissions."
            )
            if over_limit:
                self.continuation += (
                    f" Retained {self.retained} tokens. Record a pending handoff in the checkpoint. "
                    "Finish chat-bound work here. When the last tie clears, check the Run and interventions before new work. "
                    "If safe and authorized work remains, hand off with a fresh checkpoint per the architect skill."
                )
            self.schedule("resume", self.continuation)
            return
        if not self.turn:
            return
        if method == "turn/completed" and turn["id"] == self.turn:
            self.turn = None
            if self.stage == "audit":
                self.check(turn["status"])
            return
        if p.get("turnId") != self.turn:
            return
        if method == "item/completed":
            self.last = kind
            if kind == "userMessage":
                if self.stage == "audit":
                    if self.steered and self.matches(item.get("content")):
                        self.delivered = True
                        self.log("delivered", tid, self.ticket)
                    else:
                        self.stop("other-input")
                elif self.high:
                    self.request()
            if kind == "agentMessage":
                if item.get("phase") == "commentary":
                    self.last = "commentary"
                if self.delivered and self.stage == "audit":
                    self.final = item["text"] if item.get("phase") != "commentary" else ""
        if method == "thread/tokenUsage/updated":
            usage = p["tokenUsage"]
            high = threshold(usage)
            if high is None:
                return
            if high and not self.high:
                self.log(
                    "threshold",
                    tid,
                    usage["last"]["totalTokens"],
                    usage["modelContextWindow"],
                )
                (self.folder / "high").touch()
            if (
                not high
                and self.blocked.exists()
                and self.blocked.read_text() == "compacted"
            ):
                self.blocked.unlink()
                self.log("rearmed", tid)
            if self.high and not high:
                (self.folder / "high").unlink(missing_ok=True)
            self.high = high
            if high and self.last and self.last != "agentMessage":
                self.request()


def main():
    binary = sys.argv[1]
    command = [binary, *sys.argv[2:]]
    original = os.umask(0o077)
    try:
        UUID(os.environ["ORCA_AGENT_SESSION_ID"])
    except (ValueError, OSError, KeyError):
        os.umask(original)
        os.execv(binary, command)
    child = subprocess.Popen(
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        umask=original,
    )

    writes = queue.SimpleQueue()
    audit = Audit(writes.put)

    def writer():
        try:
            while (line := writes.get()) is not None:
                child.stdin.write(line)
                child.stdin.flush()
        except BrokenPipeError:
            pass
        finally:
            child.stdin.close()

    def forward():
        try:
            for line in sys.stdin.buffer:
                with audit.lock:
                    try:
                        audit.incoming(json.loads(line))
                    except Exception as exc:  # noqa: BLE001 - a failed observer must still relay the original frame
                        audit.log("error-in", type(exc).__name__)
                    writes.put(line)
        finally:
            writes.put(None)

    def terminate(*_):
        child.terminate()

    signal.signal(signal.SIGTERM, terminate)
    threading.Thread(target=writer, daemon=True).start()
    threading.Thread(target=forward, daemon=True).start()
    try:
        for line in child.stdout:
            with audit.lock:
                try:
                    event = json.loads(line)
                    if audit.consume_reply(event):
                        continue
                    audit.outgoing(event)
                except Exception as exc:  # noqa: BLE001 - a failed observer must still relay the original frame
                    audit.log("error-out", type(exc).__name__)
            sys.stdout.buffer.write(line)
            sys.stdout.buffer.flush()
    finally:
        if child.poll() is None:
            child.terminate()
        audit.log("exit", audit.session)
    return child.wait()


if __name__ == "__main__":
    sys.exit(main())
