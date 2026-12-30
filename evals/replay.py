"""Replay one UTF-8 prompt. Keep stdout private, including on failure."""

import json
import os
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

VERSION = "2.1.358"
MODEL = "claude-haiku-5-5"
SYSTEM = "Answer the request using only the supplied text."
CLAUDE = ["claude", "--safe-mode", "--restricted", "--strict-mcp-config", "--disable-slash-commands"]


def require(condition, reason):
    if not condition:
        sys.exit("replay rejected: " + reason)


def verify(raw, prompt, session, cwd):
    events = []
    for line in raw.splitlines():
        event = json.loads(line)
        require(event["session_id"] == session and event.get("parent_tool_use_id") is None, "foreign session or tool")
        if event["type"] == "rate_limit_event":
            require(event["rate_limit_info"]["isUsingOverage"] is False, "extra usage")
            continue
        if event["type"] == "system":
            if event["subtype"] in {"ui_invalidate", "thinking_tokens"}:
                continue
            require(event["subtype"] == "init", f"unexpected system event {event['subtype']}")
        events.append(event)

    init, user, *answers, result = events
    expected = dict(type="system", subtype="init", cwd=str(cwd), claude_code_version=VERSION,
                    model=MODEL, apiKeySource="none", served_by_anthropic=True, permissionMode="default",
                    output_style="default", tools=[], skills=[], slash_commands=[], mcp_servers=[], additional_directories=[])
    for key, value in expected.items():
        require(init.get(key) == value, f"unexpected init {key}")
    require(set(init["agents"]) <= {"claude", "Explore", "general-purpose", "Plan"}, "custom agent")
    require(all(p["path"] == "builtin" for p in init["plugins"]), "custom plugin")
    require(user["type"] == "user" and user["isReplay"] is True and
            user["message"] == {"role": "user", "content": prompt}, "wrong user input")
    text = []
    for event in answers:
        require(event["type"] == "assistant", "unexpected event or extra user input")
        message = event["message"]
        require(message["role"] == "assistant" and message["model"] == MODEL, "unexpected assistant")
        for block in message["content"]:
            require(block["type"] in ("thinking", "redacted_thinking", "text"), "non-text action")
            if block["type"] == "text":
                text.append(block["text"])
    require(result["type"] == "result" and result["subtype"] == "success" and result["is_error"] is False
            and result["num_turns"] == 1 and result["stop_reason"] == "end_turn", "incomplete turn")
    require(set(result["modelUsage"]) == {MODEL} and result["modelUsage"][MODEL]["provider"] == "firstParty",
            "unexpected provider or model")
    require(text and result["result"].strip() and result["result"] == "".join(text), "missing or mismatched answer")


def replay(cwd):
    prompt = sys.stdin.buffer.read().decode()
    require(prompt.strip(), "empty prompt")
    require(not prompt.startswith("/"), "use a fixed lead-in before slash commands in every arm")
    env = {key: os.environ[key] for key in ("HOME", "PATH", "USER") if key in os.environ}
    env.update(CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1", CLAUDE_CODE_NO_MODEL_FALLBACK="1",
               CLAUDE_CODE_DISABLE_ENVIRONMENT_INFO="1", CLAUDE_CODE_DISABLE_CURRENT_DATE="1",
               CLAUDE_CODE_DISABLE_FILE_MENTIONS="1", CLAUDE_CODE_DISABLE_ATTACHMENTS="1")
    options = dict(env=env, cwd=cwd, stdout=subprocess.PIPE)
    version = subprocess.check_output(["claude", "--version"], env=env, cwd=cwd, timeout=10)
    require(version.decode().strip() == VERSION + " (Claude Code)", "unexpected Claude Code version")
    auth = subprocess.run([*CLAUDE, "auth", "status", "--json"], **options, timeout=15)
    account = json.loads(auth.stdout)
    require(auth.returncode == 0 and account["loggedIn"] and account["authMethod"] == "claude.ai"
            and account["apiProvider"] == "firstParty" and str(account["subscriptionType"]).lower() in ("pro", "max", "team"),
            "need first-party Claude Pro, Max or Team OAuth")

    session = str(uuid.uuid4())
    data = dict(type="user", session_id=session, message=dict(role="user", content=prompt))
    command = [*CLAUDE, "-p", "--tools", "", "--no-session-persistence", "--session-id", session,
               "--model", MODEL, "--effort", "low", "--system-prompt", SYSTEM, "--max-turns", "1",
               "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--replay-user-messages"]
    try:
        run = subprocess.run(command, input=(json.dumps(data) + "\n").encode(), **options, timeout=120)
    except subprocess.TimeoutExpired as error:
        sys.stdout.buffer.write(error.stdout or b"")
        sys.exit(124)
    sys.stdout.buffer.write(run.stdout)
    require(run.returncode == 0, f"Claude exited {run.returncode}")
    try:
        verify(run.stdout, prompt, session, cwd)
    except (KeyError, ValueError, TypeError, AttributeError):
        sys.exit("replay rejected: malformed or incomplete stream")


if __name__ == "__main__":
    require(len(sys.argv) == 1, "usage: python3 -I evals/replay.py < prompt")
    with tempfile.TemporaryDirectory() as folder:
        replay(Path(folder).resolve())
