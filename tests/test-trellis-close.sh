#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
python3 - <<'PY'
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from uuid import uuid4

script = Path(".agents/skills/trellis-close/scripts/timeline.py").resolve()
thread = str(uuid4())
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve()
    folder = root / "sessions" / "2026"
    folder.mkdir(parents=True)
    repo = root / "checkout"
    repo.mkdir()
    log = folder / f"rollout-date-{thread}.jsonl"
    env = dict(os.environ, CODEX_HOME=str(root), CODEX_THREAD_ID=thread)

    def run(*args, success=True):
        proc = subprocess.run([sys.executable, script, *args], env=env, cwd=repo, capture_output=True, text=True)
        assert (proc.returncode == 0) == success, proc
        assert "private" not in proc.stdout + proc.stderr, proc
        return proc.stdout

    def event(kind, **payload):
        return json.dumps({"type": kind, "payload": payload, "timestamp": "2026-12-13T10:00:00Z"}) + "\n"

    def message(role, text, phase=None):
        kind = "input_text" if role == "user" else "output_text"
        return event("response_item", type="message", role=role, phase=phase, content=[{"type": kind, "text": text}])

    run(success=False)
    records = [
        event("session_meta", id=thread, cwd=str(repo)),
        message("user", "keep one owner"),
        event("response_item", type="function_call_output", output="private"),
        event("compacted", replacement_history=[message("user", "private")]),
        message("developer", "private"),
        message("assistant", "private", "commentary"),
        message("assistant", "allow delegation", "final_answer"),
        event("compacted"),
        message("user", "review"),
        '{"private":',
    ]
    log.write_text("".join(records))
    index = run()
    assert "keep one owner" not in index and "allow delegation" not in index
    assert index.index("U2") < index.index("L4") < index.index("A7") < index.index("L8") < index.index("U9")
    assert "Unreadable lines 1" in index
    assert json.loads(run("--message", "2")) == "keep one owner"
    assert json.loads(run("--message", "7")) == "allow delegation"
    for line in (1, 3, 4, 5, 6, 10):
        run("--message", str(line), success=False)
    for meta in (event("session_meta", id=thread, cwd=str(root)), event("session_meta", id=str(uuid4()), cwd=str(repo))):
        log.write_text(meta + message("user", "private"))
        run("--message", "2", success=False)
    env.pop("CODEX_THREAD_ID")
    run(success=False)
print("Trellis close timeline verified.")
PY
