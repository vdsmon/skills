"""Suggest a handoff when an Antigravity transcript shows a heavy context. Silent on anything it cannot read.

  python3 -IB bin/context_health.py <transcript_path>
"""

import json
import os
import sys
from pathlib import Path


def limit(name, default):
    try:
        return int(os.environ[name])
    except (KeyError, ValueError):
        return default


def lean(path):
    """The full transcript's much smaller sibling carries the same token and checkpoint fields."""
    if path.name.endswith("transcript_full.jsonl"):
        sibling = path.with_name("transcript.jsonl")
        if os.access(sibling, os.R_OK):
            return sibling
    return path


def measure(path):
    """(tokens in the latest model call, compactions, tokens in the first call after the latest one)."""
    latest, compactions, floor, pending_floor = 0, 0, None, False
    with path.open(encoding="utf-8", errors="replace") as transcript:
        for text in transcript:
            if "PLANNER_RESPONSE" not in text and "CHECKPOINT" not in text:
                continue
            try:
                row = json.loads(text)
                kind = row.get("type")
                if kind == "CHECKPOINT":
                    # The counts from before a compaction no longer describe the context.
                    latest, floor, pending_floor = 0, None, True
                    compactions += 1
                elif kind == "PLANNER_RESPONSE":
                    latest = int(row.get("input_tokens") or 0) + int(row.get("cache_read_tokens") or 0)
                    if pending_floor:
                        floor, pending_floor = latest, False
            except (ValueError, TypeError, AttributeError):
                continue
    return latest, compactions, floor


def advice(path):
    latest, compactions, floor = measure(lean(path))
    heavy = latest >= limit("CREW_CONTEXT_WARN_TOKENS", 400_000)
    if not heavy and (floor is None or floor < limit("CREW_FLOOR_WARN_TOKENS", 120_000)):
        return None
    history = ""
    if floor is not None:
        history = f" ({compactions} compactions, post-compaction floor ~{round(floor / 1000)}k)"
    return (f"Context check: ~{round(latest / 1000)}k tokens{history}. "
            "Consider a clean handoff to a fresh Architect at a good milestone.")


if __name__ == "__main__":
    try:
        if text := advice(Path(sys.argv[1])):
            print(text)
    except (OSError, IndexError):
        pass
