#!/usr/bin/env bash
# Exercise Claude Code in a temporary home with local stand-ins for the API and Orca.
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
crew = root / ".agents/skills/crew"
session = "11111111-2222-4333-8444-555555555555"
pointer = "[architect.md](architect.md)"
start = "crew role set architect --mission"
requests, fails = [], 0


def text_of(path):
    """A file's text as it stands inside a request."""
    return json.dumps(path.read_text().strip())[1:-1]


def check(name, passed):
    global fails
    print("ok  " if passed else "FAIL", name)
    fails += not passed


class Api(http.server.BaseHTTPRequestHandler):
    """Answers with text, except that a turn that brings the skill reads the role file it names and obeys its start
    section."""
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
        command = None
        base = re.search(r"Base directory for this skill: ([^\\\s]+)", seen)
        if base and pointer in seen and not results:
            command = f"cat {base[1]}/architect.md"
        elif start in seen and results == 1:
            command = "crew role set architect --mission mission.md"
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
    run = subprocess.run([sys.executable, "-I", root / "evals/replay.py"], env={"PATH": ""}, input=b"/crew test",
                         capture_output=True)
    check("replay rejects leading slash commands before launch", run.returncode and b"lead-in" in run.stderr)

    for folder in (".claude/skills", "bin", "work"):
        (home / folder).mkdir(parents=True)
    # What ./install and the Claude settings provide.
    (home / ".claude/skills/crew").symlink_to(crew)
    (home / "bin/crew").symlink_to(root / "bin/crew")
    orca = home / "bin/orca"
    orca.write_text("""#!/bin/sh\necho '{"result": {"dispatch": {"depth": 1}}}'\n""")
    orca.chmod(0o755)
    # As long as the guide lets a mission record be.
    (home / "work/mission.md").write_text("# The confirmed mission\n" + "Its limits.\n" * 330)
    (home / "work/brief.md").write_text("# The front this Driver owns\n")
    settings = json.loads((root / "hooks/claude.json").read_text())
    for groups in settings["hooks"].values():
        for hook in (hook for group in groups for hook in group["hooks"]):
            hook["command"] = shlex.quote(str(root / hook["command"]))
    (home / ".claude/settings.json").write_text(json.dumps(settings))
    # Built from nothing, so the caller's own session, account and Orca identity cannot leak in.
    env = {"HOME": str(home), "CREW_HOME": str(home / "crew"), "PATH": f"{home}/bin:{os.environ['PATH']}",
           "ORCA_CLI_COMMAND": str(orca),
           "ANTHROPIC_API_KEY": "stand-in", "ANTHROPIC_BASE_URL": f"http://127.0.0.1:{api.server_port}",
           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}
    marker = home / f"crew/roles/claude-{session}"

    def turn(*args):
        """The requests one turn made, each as text."""
        before = len(requests)
        run = subprocess.run(["claude", "-p", *args], cwd=home / "work", env=env, stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=60)
        if run.returncode:
            check(f"claude {args[-1]} exits 0: {(run.stdout + run.stderr).strip()[:300]}", False)
        return [json.dumps(request) for request in requests[before:]] or [""]

    architect = text_of(crew / "architect.md")
    first = turn("--session-id", session, "hello")[0]
    check("Claude Code lists the skill", "crew: Victor's crew" in first)
    check("a session that only lists it has no role", architect not in first and not marker.exists())
    started = turn("--resume", session, "--allowedTools", "Bash", "--", "/crew check the build")
    check("/crew loads the skill with the request, not yet the role", pointer in started[0] and "check the build" in started[0]
          and architect not in started[0])
    check("the file it names holds the role", architect in started[-1])
    check("crew role set marks the session Claude Code runs", marker.is_file())
    check("and returns the Claude host guide", f"{crew}/hosts/claude-code.md" in started[-1])

    driver = "22222222-3333-4444-8555-666666666666"
    turn("--session-id", driver, "hello")
    subprocess.run(["crew", "role", "set", "driver", "--mission", "brief.md", "--dispatch", "ctx_1", "--session", "claude", driver],
                   cwd=home / "work", env=env, check=True, stdout=subprocess.DEVNULL)
    for role, sid, mission in (("architect", session, "mission.md"), ("driver", driver, "brief.md")):
        turn("--resume", sid, "/compact")
        restored = turn("--resume", sid, "next")[0]
        check(f"a compaction gives the {role} its role and mission back once, whole", restored.count("<crew-role>") == 1
              and text_of(crew / f"{role}.md") in restored and text_of(home / "work" / mission) + "\\n</crew-role>" in restored)
    check("and the driver the command that prints its assignment", "orca orchestration brief --dispatch ctx_1" in restored)
    notice = "This session is a fork with a new ID"
    check("a normal start and a resume hear nothing of forks", not any(notice in json.dumps(request) for request in requests))
    fork = "66666666-7777-4888-8999-aaaaaaaaaaaa"
    forked = turn("--resume", session, "--fork-session", "--session-id", fork, "in the fork")[0]
    check("the first request of a fork says once that no role follows it", forked.count(notice) == 1)
    subprocess.run(["crew", "role", "clear", "--session", "claude", session], env=env, check=True, stdout=subprocess.DEVNULL)
    turn("--resume", session, "/compact")
    check("a mission that ended does not come back", "<crew-role>" not in turn("--resume", session, "next")[0])

print("all passed" if not fails else f"{fails} failed")
sys.exit(bool(fails))
PY
