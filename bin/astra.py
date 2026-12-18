"""Resolve the newest listed Astra without launching a model."""

import json
import os
import re
from pathlib import Path


def latest():
    home = Path(os.environ.get("CODEX_HOME") or "~/.codex").expanduser()
    try:
        models = json.loads((home / "models_cache.json").read_text())["models"]
    except (OSError, ValueError, KeyError, TypeError):
        return ""
    found = []
    if isinstance(models, list):
        for model in models:
            if isinstance(model, dict) and model.get("visibility") == "list":
                match = re.fullmatch(r"gpt-(\d+(?:\.\d+)*)-astra", str(model.get("slug")))
                if match:
                    found.append((tuple(map(int, match[1].split("."))), match[0]))
    return max(found)[1] if found else ""


if __name__ == "__main__":
    print(latest())
