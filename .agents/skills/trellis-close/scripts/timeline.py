"""Index this Codex thread without dumping the transcript or replaying compacted history."""

import argparse
import json
import os
from pathlib import Path
from uuid import UUID


def transcript():
    thread = os.environ.get("CODEX_THREAD_ID", "")
    try:
        thread = str(UUID(thread))
    except ValueError:
        raise SystemExit("No current Codex thread. Coverage unknown.") from None
    root = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex") / "sessions"
    files = list(root.rglob(f"rollout-*-{thread}.jsonl"))
    if len(files) != 1:
        raise SystemExit("No unique local transcript. Coverage unknown.")
    return thread, files[0]


def main(message):
    thread, path = transcript()
    lines = []
    gaps = 0
    last = None
    with path.open("rb") as source:
        meta = json.loads(next(source, b"{}"))
        info = meta.get("payload", {})
        if meta.get("type") != "session_meta" or info.get("id") != thread or not info.get("cwd"):
            raise SystemExit("Unverified session. Coverage unknown.")
        if not Path(info["cwd"]).resolve().is_relative_to(Path.cwd().resolve()):
            raise SystemExit("Session started outside this checkout. Coverage unknown.")
        for number, raw in enumerate(source, 2):
            try:
                row = json.loads(raw)
            except ValueError:
                gaps += 1
                continue
            last = row.get("timestamp", last)
            if row.get("type") == "compacted":
                if message is None:
                    print("Messages", *lines)
                    print(f"Compacted L{number} {row.get('timestamp')}")
                lines.clear()
                continue
            item = row.get("payload")
            if row.get("type") != "response_item" or not isinstance(item, dict) or item.get("type") != "message":
                continue
            role = item.get("role")
            if role == "user":
                kind = "input_text"
            elif role == "assistant" and item.get("phase") == "final_answer":
                kind = "output_text"
            else:
                continue
            lines.append(f"{role[0].upper()}{number}")
            if number == message:
                parts = [p["text"] for p in item["content"] if p.get("type") == kind]
                text = " ".join(parts)
                print(json.dumps(text[:2000], ensure_ascii=False))
                if len(text) > 2000:
                    print("Excerpt truncated.")
                return
    if message is not None:
        raise SystemExit("No indexed message at that line.")
    print("Messages", *lines)
    print(f"U = user role, A = final answer. Last logged event {last}. Unreadable lines {gaps}.")
    print("Only logged events are visible. Missing markers do not exclude compaction.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--message", type=int, help="Show up to 2000 text characters from an indexed line")
    try:
        main(parser.parse_args().message)
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        raise SystemExit("Transcript unavailable or unsupported. Coverage unknown.") from None
