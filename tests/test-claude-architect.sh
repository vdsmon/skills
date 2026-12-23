#!/usr/bin/env bash
# Runs the installed Claude Code through the architect role: the skill is found, only an explicit call appoints the
# session, through the file the skill names, crew role set marks it, a compaction restores the role, and a fork hears that no role follows it. Also checks
# which Orca identity a session's commands carry. The home is temporary and a local server stands in for the API, so no
# real session, setting or paid call is involved.
set -u
command -v claude >/dev/null || { echo "skip: Claude Code is not installed"; exit 0; }
exec python3 -B - "$(cd "$(dirname "$0")/.." && pwd)" <<'PY'
import http.server
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

root = Path(sys.argv[1])
session = "11111111-2222-4333-8444-555555555555"
pointer = "Read [architect.md](architect.md) whole"
appointment = "On explicit appointment only, run `crew role set`"
requests, fails = [], 0


def check(name, passed):
    global fails
    print("ok  " if passed else "FAIL", name)
    fails += not passed


class Api(http.server.BaseHTTPRequestHandler):
    """Answers with text, except that a turn that brings the skill reads the role file it names and obeys the
    appointment instruction in there, and that "whose terminal <n>", the n-th such prompt of a session, runs a command that tells."""
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, body, kind="application/json"):
        self.send_response(200)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.reply(b"{}")

    do_HEAD = do_GET

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        if "/messages" not in self.path or "count_tokens" in self.path:
            return self.reply(b'{"input_tokens": 10}')
        requests.append(request)
        seen = json.dumps(request["messages"])
        results = seen.count('"type": "tool_result"')
        asked = re.findall(r"whose terminal (\d)", seen)
        command = None
        base = re.search(r"Base directory for this skill: ([^\\\s]+)", seen)
        if base and pointer in seen and not results:
            command = f"cat {base[1]}/architect.md"
        elif appointment in seen and results == 1:
            command = "crew role set"
        elif asked and results < int(asked[-1]):
            command = 'echo "runs as ${ORCA_TERMINAL_HANDLE:-nobody} in ${ORCA_PANE_KEY:-no pane}"'
        if request.get("tools") and command:
            stop, block = "tool_use", {"type": "tool_use", "id": f"toolu_{len(requests)}", "name": "Bash", "input": {}}
            delta = {"type": "input_json_delta",
                     "partial_json": json.dumps({"command": command, "description": "Stand-in command"})}
        else:
            stop, block = "end_turn", {"type": "text", "text": ""}
            delta = {"type": "text_delta", "text": "<summary>Stand-in summary.</summary>"}
        events = [
            {"type": "message_start", "message": {
                "id": "msg_1", "type": "message", "role": "assistant", "model": request["model"], "content": [],
                "stop_reason": None, "stop_sequence": None, "usage": {"input_tokens": 10, "output_tokens": 1}}},
            {"type": "content_block_start", "index": 0, "content_block": block},
            {"type": "content_block_delta", "index": 0, "delta": delta},
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": 5}},
            {"type": "message_stop"},
        ]
        self.reply("".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode(), "text/event-stream")


api = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Api)
threading.Thread(target=api.serve_forever, daemon=True).start()

with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
    home = Path(tmp).resolve()
    for folder in (".claude/skills", "bin", "work"):
        (home / folder).mkdir(parents=True)
    # What ./install and the Claude settings provide.
    (home / ".claude/skills/crew").symlink_to(root / ".agents/skills/crew")
    (home / "bin/crew").symlink_to(root / "bin/crew")
    settings = json.loads((root / "hooks/claude.json").read_text())
    for groups in settings["hooks"].values():
        for hook in (hook for group in groups for hook in group["hooks"]):
            hook["command"] = shlex.quote(str(root / hook["command"]))
    (home / ".claude/settings.json").write_text(json.dumps(settings))
    # Built from nothing, so the caller's own session, account and Orca identity cannot leak in.
    env = {"HOME": str(home), "CREW_HOME": str(home / "crew"), "PATH": f"{home}/bin:{os.environ['PATH']}",
           "ANTHROPIC_API_KEY": "stand-in", "ANTHROPIC_BASE_URL": f"http://127.0.0.1:{api.server_port}",
           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}
    marker = home / f"crew/roles/claude-{session}"

    def turn(*args, **extra):
        """The requests one turn made, each as text, with <extra> in Claude Code's environment."""
        before = len(requests)
        run = subprocess.run(["claude", "-p", *args], cwd=home / "work", env={**env, **extra}, stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=60)
        if run.returncode:
            check(f"claude {args[-1]} exits 0: {(run.stdout + run.stderr).strip()[:300]}", False)
        return [json.dumps(request) for request in requests[before:]] or [""]

    first = turn("--session-id", session, "hello")[0]
    check("Claude Code lists the skill", "crew: Victor's crew" in first)
    check("a session that only lists it has no role", "## Mission command" not in first and not marker.exists())
    appointed = turn("--resume", session, "--allowedTools", "Bash", "--", "/crew check the build")
    check("/crew loads the skill with the request, not yet the role", pointer in appointed[0] and "check the build" in appointed[0]
          and "## Mission command" not in appointed[0])
    check("the file it names holds the role and the instruction to appoint the session",
          "## Mission command" in appointed[-1] and appointment in appointed[-1])
    check("crew role set marks the session Claude Code runs", marker.is_file())
    check("and returns the Claude host guide", f"{root}/.agents/skills/crew/hosts/claude-code.md" in appointed[-1])
    turn("--resume", session, "/compact")
    restored = turn("--resume", session, "next")[0]
    check("a compaction restores the role once", restored.count("<crew-architect>") == 1)
    check("whole, not as a preview", "[Workers and scrutiny](workers.md)" in restored and "</crew-architect>" in restored)
    notice = "This session is a fork with a new ID"
    check("a normal start and a resume hear nothing of forks", not any(notice in json.dumps(request) for request in requests))
    fork = "66666666-7777-4888-8999-aaaaaaaaaaaa"
    forked = turn("--resume", session, "--fork-session", "--session-id", fork, "in the fork")[0]
    check("the first request of a fork says once that no role follows it", forked.count(notice) == 1)

    background = "22222222-2222-4333-8444-555555555555"
    ask = ("--allowedTools", "Bash", "--")
    asked = turn("--session-id", background, *ask, "whose terminal 1", CLAUDE_JOB_DIR=str(home / "job"),
                 ORCA_TERMINAL_HANDLE="term_inherited", ORCA_PANE_KEY="inherited")
    check("a background session's commands drop the Orca identity it inherited", "runs as nobody in no pane" in asked[-1])
    asked = turn("--resume", background, *ask, "whose terminal 2", ORCA_TERMINAL_HANDLE="term_own", ORCA_PANE_KEY="own")
    check("and keep their own once it is resumed in a terminal", "runs as term_own in own" in asked[-1])

print("all passed" if not fails else f"{fails} failed")
sys.exit(bool(fails))
PY
