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
skills = root / ".agents/skills"
coordination = skills / "coordination"
session = "11111111-2222-4333-8444-555555555555"
requests, fails = [], 0


def text_of(path):
    """A file's text as it stands inside a request."""
    return json.dumps(path.read_text().strip())[1:-1]


def check(name, passed):
    global fails
    print("ok  " if passed else "FAIL", name)
    fails += not passed


class Api(http.server.BaseHTTPRequestHandler):
    """Answers with text, except that a turn that brings the coordination skill reads the Coordinator's guide and takes
    the role."""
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
        base = re.search(r"Base directory for this skill: ([^\\\s]+/coordination)\b", seen)
        if base and results < 2:
            command = (f"cat {base[1]}/coordinator.md", f"{base[1]}/scripts/role.py set --mission mission.md")[results]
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
    run = subprocess.run([sys.executable, "-I", root / "evals/replay.py"], env={"PATH": ""}, input=b"/coordination test",
                         capture_output=True)
    check("replay rejects leading slash commands before launch", run.returncode and b"lead-in" in run.stderr)

    for folder in (".claude/skills", ".agents/hooks", "work"):
        (home / folder).mkdir(parents=True)
    # What ./install and the Claude settings provide.
    new = ("coordination", "research", "review", "onboarding")
    for name in new:
        (home / ".claude/skills" / name).symlink_to(skills / name)
    role = home / ".claude/skills/coordination/scripts/role.py"
    orca = home / "orca"
    orca.write_text("""#!/bin/sh\necho '{"result": {"dispatch": {"depth": 1}}}'\n""")
    orca.chmod(0o755)
    # As long as the guides let a mission record and the brief of a delegated part be.
    (home / "work/mission.md").write_text("# The confirmed mission\n" + "Its limits.\n" * 330)
    (home / "work/brief.md").write_text("# The delegated part\n" + "Its limits.\n" * 457)
    settings = json.loads((root / "hooks/claude.json").read_text())
    for groups in settings["hooks"].values():
        for hook in (hook for group in groups for hook in group["hooks"]):
            installed = home / ".agents" / hook["command"]
            installed.symlink_to(root / hook["command"])
            hook["command"] = shlex.quote(str(installed))
    (home / ".claude/settings.json").write_text(json.dumps(settings))
    # Built from nothing, so the caller's own session, account and Orca identity cannot leak in.
    env = {"HOME": str(home), "PATH": os.environ["PATH"], "PYTHONDONTWRITEBYTECODE": "1", "ORCA_CLI_COMMAND": str(orca),
           "ANTHROPIC_API_KEY": "stand-in", "ANTHROPIC_BASE_URL": f"http://127.0.0.1:{api.server_port}",
           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}
    marker = home / f".agents/state/roles/claude-{session}"

    def turn(*args):
        """The requests one turn made, each as text."""
        before = len(requests)
        run = subprocess.run(["claude", "-p", *args], cwd=home / "work", env=env, stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=60)
        if run.returncode:
            check(f"claude {args[-1]} exits 0: {(run.stdout + run.stderr).strip()[:300]}", False)
        return [json.dumps(request) for request in requests[before:]] or [""]

    def loads(name, request):
        return f"Base directory for this skill: {home}/.claude/skills/{name}\\n" in request

    guide = text_of(coordination / "coordinator.md")
    first = turn("--session-id", session, "hello")[0]
    for name in new:
        described = re.findall(r"^description: (.+)$", (skills / name / "SKILL.md").read_text(), re.M)
        check(f"Claude Code lists {name} to the model as its file describes it", re.search(rf"\\n- {name}[ :]", first)
              and all(json.dumps(text)[1:-1] in first for text in described))
    check("a session that only lists the skills has no role", guide not in first and not marker.exists())
    # Without this skill Claude Code 2.1.358 takes /review as another name of its own /code-review.
    typed = turn("/review the plan")[0]
    check("a typed /review loads the skill with the request", loads("review", typed) and "the plan" in typed)
    started = turn("--resume", session, "--allowedTools", "Bash", "--", "/coordination check the build")
    check("/coordination loads the skill with the request, not yet the role", loads("coordination", started[0])
          and "check the build" in started[0] and guide not in started[0])
    check("the skill names the guide, and the guide the command", "(coordinator.md)" in started[0] and "role.py" in guide)
    check("the guide arrives whole", guide in started[-1])
    check("role.py set marks the session Claude Code runs", marker.is_file())
    check("and returns the Claude host guide", f"{coordination}/hosts/claude-code.md" in started[-1])

    delegated = "22222222-3333-4444-8555-666666666666"
    turn("--session-id", delegated, "hello")
    subprocess.run([role, "set", "--mission", "brief.md", "--dispatch", "ctx_1", "--session", "claude", delegated],
                   cwd=home / "work", env=env, check=True, stdout=subprocess.DEVNULL)
    for sid, mission, caller in ((session, "mission.md", "you answer to Victor."),
                                 (delegated, "brief.md", "you answer to whoever delegated it.")):
        turn("--resume", sid, "/compact")
        restored = turn("--resume", sid, "next")[0]
        check(f"a compaction gives the guide and {mission} back once, whole, and says {caller}",
              restored.count("<session-role>") == 1 and caller in restored
              and guide in restored and text_of(home / "work" / mission) + "\\n</session-role>" in restored)
    check("and the delegated part the command that prints its assignment", "orca orchestration brief --dispatch ctx_1" in restored)
    notice = "This session is a fork with a new ID"
    check("a normal start and a resume hear nothing of forks", not any(notice in json.dumps(request) for request in requests))
    fork = "66666666-7777-4888-8999-aaaaaaaaaaaa"
    forked = turn("--resume", session, "--fork-session", "--session-id", fork, "in the fork")[0]
    check("the first request of a fork says once that no role follows it, and what sets one", forked.count(notice) == 1
          and f"`{coordination}/scripts/role.py set`" in forked)
    subprocess.run([role, "clear", "--session", "claude", session], env=env, check=True, stdout=subprocess.DEVNULL)
    turn("--resume", session, "/compact")
    check("a mission that ended does not come back", "<session-role>" not in turn("--resume", session, "next")[0])

print("all passed" if not fails else f"{fails} failed")
sys.exit(bool(fails))
PY
